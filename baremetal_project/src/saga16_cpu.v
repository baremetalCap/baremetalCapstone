// ============================================================================
//  saga16_cpu.v - the SAGA-16 processor (multi-cycle, spec v1.1)
// ----------------------------------------------------------------------------
//  Every instruction goes FETCH -> DECODE -> EXEC, plus extra steps for
//  memory reads, stack reads, printing and graphics. One instruction
//  finishes ("retires") before the next one starts.
//
//  Memories (RAM and framebuffer) live outside this module, in
//  saga16_core.v. They are block RAMs with a 1-clock read delay: an
//  address given in one state returns its data in the next state.
// ============================================================================
`timescale 1ns/1ps
module saga16_cpu #(
    parameter VSYNC_SIM   = 1,  // 1 = VSYNC just counts a frame (simulation)
                                // 0 = VSYNC waits for frame_tick (real screen)
    parameter ANOM_ENGINE = 1   // 1 = anomaly engine + shadow stack built in
                                // 0 = left out (only used to prove it costs no cycles)
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        go,          // 1 = may start the next instruction (pause / step / trace pacing)

    // main RAM, 32K x 16 (addresses 0x0000-0x7FFF)
    output reg  [14:0] ram_addr,
    output reg  [15:0] ram_wdata,
    output reg         ram_we,
    input  wire [15:0] ram_rdata,

    // framebuffer, 4800 x 16 (addresses 0x8000-0x92BF)
    output reg  [12:0] fb_addr,
    output reg  [15:0] fb_wdata,
    output reg         fb_we,
    input  wire [15:0] fb_rdata,
    // text memory, 80 x 25 characters at 0xA000-0xA7CF (Section 10b)
    output reg  [10:0] txt_addr,
    output reg  [15:0] txt_wdata,
    output reg         txt_we,
    input  wire [15:0] txt_rdata,

    // console: characters printed by PUTC / PUTS / PRINT_INT
    output wire        out_valid,
    output reg  [7:0]  out_data,
    input  wire        out_ready,
    // console: characters read by GETC
    input  wire        in_valid,
    input  wire [7:0]  in_data,
    output wire        in_ack,

    // memory-mapped devices
    output reg  [5:0]  leds,        // 0xFF00, bit = 1 means LED on
    input  wire [3:0]  buttons,     // 0xFF01, bit = 1 means pressed
    input  wire [15:0] key_in,      // 0xFF02, keyboard: bit15 = a key is waiting, bits 7:0 = its code
    output reg         key_rd,      // 1 clock: a program read 0xFF02 (the key is taken)
    input  wire        frame_tick,  // one pulse per screen frame

    // status, for the board and for the test bench
    output reg         halted,
    output reg         fatal,
    output reg         retire,      // 1 for one clock when an instruction finishes
    output reg  [15:0] retire_pc,
    output wire [15:0] retire_ir,
    output wire [2:0]  retire_anom, // anomaly raised by the finished instruction (0 = none)
    output wire        fetching,    // 1 = waiting at the start of an instruction
    output wire        rec_hold,    // 1 = after a trap: the flight recorder keeps the crash

    // live view of the registers, for the telemetry unit (Section 5)
    output wire [111:0] dbg_regs,   // R1..R7, 16 bits each (R0 is always 0)
    output wire [15:0]  dbg_sp,
    output wire [3:0]   dbg_flags
);

    // ------------------------------------------------------------------
    //  Constants
    // ------------------------------------------------------------------
    localparam OP_LD = 4'h8, OP_ST = 4'h9, OP_LEA = 4'hA, OP_BR = 4'hB,
               OP_JMP = 4'hC, OP_CALL = 4'hD, OP_MISC = 4'hE, OP_SYS = 4'hF;
    localparam M_RET = 3'd0, M_PUSH = 3'd1, M_POP = 3'd2, M_HALT = 3'd3,
               M_NOP = 3'd4, M_CMP  = 3'd5, M_MOV = 3'd6, M_MUL  = 3'd7;
    localparam X_SYS = 3'd0, X_PLOT = 3'd1, X_PEEK = 3'd2, X_TILE = 3'd3,
               X_CLS = 3'd4, X_VSYNC = 3'd5, X_RAND = 3'd6;
    localparam ALU_SUB = 4'd1, ALU_MUL = 4'd8;

    localparam S_FETCH    = 5'd0,  S_DECODE   = 5'd1,  S_EXEC     = 5'd2,
               S_LDR      = 5'd3,  S_LDF      = 5'd4,  S_RET      = 5'd5,
               S_POP      = 5'd6,  S_OUT      = 5'd7,  S_GETC     = 5'd8,
               S_PUTS_RD  = 5'd9,  S_PUTS_CHK = 5'd10, S_PUTS_OUT = 5'd11,
               S_PI_SIGN  = 5'd12, S_PI_DIG   = 5'd13, S_PI_OUT   = 5'd14,
               S_PLOT     = 5'd15, S_PEEK     = 5'd16, S_TILE     = 5'd17,
               S_CLS      = 5'd18, S_VSYNC    = 5'd19, S_HALT     = 5'd20,
               S_LDT      = 5'd21;

    // ------------------------------------------------------------------
    //  Architectural state
    // ------------------------------------------------------------------
    reg [15:0] R [0:7];        // R0 is never written, so it stays 0
    reg [15:0] PC, SP, IR;
    reg [3:0]  FLAGS;          // {Z, N, C, V}
    reg [4:0]  state;

    // helpers for multi-step instructions
    reg [15:0] pptr;           // PUTS pointer
    reg [15:0] pval;           // PRINT_INT value being converted
    reg [2:0]  pidx;           // PRINT_INT digit position (0 = ten-thousands)
    reg [3:0]  pdig;           // PRINT_INT current digit
    reg        pstart;         // PRINT_INT has printed a digit already
    reg [12:0] gaddr;          // graphics: framebuffer word address
    reg [15:0] gword;          // graphics: word to write (TILE / CLS)
    reg [3:0]  gcol;           // graphics: PLOT colour
    reg [3:0]  gshift;         // graphics: nibble position (12, 8, 4, 0)
    reg [12:0] cnt;            // graphics: loop counter

    // devices
    reg [15:0] lfsr;           // RAND state
    reg [15:0] frame;          // frame counter (0xFF03)
    reg [31:0] cyc;            // clock-cycle counter (0xFF04 / 0xFF05)
    reg [15:0] cyc_hi;         // high half, latched when CYC_LO is read

    assign retire_ir = IR;

    // anomaly codes, same numbers as the C model:
    // 1 STACK_OVERFLOW, 2 STACK_UNDERFLOW, 3 INVALID_JUMP, 4 NULL_ADJACENT_DEREF,
    // 6 RETURN_MISMATCH (shadow stack)
    // (5 INFINITE_LOOP is a C-model-only check)
    // Every check is a small circuit that works in the same clock tick as the
    // instruction, so the engine adds no clock cycles (see tools/test_zero_cost.sh).
    reg [2:0] anom;

    // ---- the anomaly trap (OS 1.2 crash report) ----
    // 0xFF06 TRAP: 0 = off (after reset). Any other value arms the trap: then a
    // hardware anomaly (1, 2, 3, 4 or 6) does not halt the CPU. The faulting
    // instruction is cancelled, its details are frozen in the registers below, SP and
    // the shadow stack start again, and the CPU jumps to the address in TRAP. TRAP
    // goes back to 0, so a fault inside the handler halts as before.
    //   0xFF07 PC of the faulting instruction   0xFF08 anomaly code   0xFF09 SP
    //   0xFF0A the instruction itself           0xFF0B FLAGS
    //   0xFF10-0xFF17 the 8 instructions finished before it (PC, oldest first)
    // The history (and the flight recorder) stop recording at a trap and start again
    // when TRAP is written.
    reg [15:0] trap_vec, tr_pc, tr_sp, tr_ir;
    reg [2:0]  tr_code;
    reg [3:0]  tr_flags;
    reg [15:0] hist [0:7];
    reg        hist_frz;
    wire       armed = ANOM_ENGINE && (trap_vec != 16'd0);
    assign rec_hold = hist_frz;

    // shadow stack: a private copy of the last 32 return addresses. CALL writes
    // it, RET compares with it. Programs cannot read or write it.
    localparam SHADOW_DEPTH = 32;
    reg [15:0] shadow [0:SHADOW_DEPTH-1];
    reg [15:0] sdepth;                       // CALLs not yet returned
    wire [15:0] sdepth_m1 = sdepth - 16'd1;
    wire [15:0] shadow_top = shadow[sdepth_m1[4:0]];
    assign retire_anom = anom;
    assign fetching    = (state == S_FETCH);
    assign dbg_regs    = {R[1], R[2], R[3], R[4], R[5], R[6], R[7]};
    assign dbg_sp      = SP;
    assign dbg_flags   = FLAGS;

    // ------------------------------------------------------------------
    //  Decode (fields of the current instruction)
    // ------------------------------------------------------------------
    wire [3:0]  op  = IR[15:12];
    wire [2:0]  dr  = IR[11:9];          // destination, or sub-opcode
    wire        imf = IR[5];
    wire [15:0] i5  = {{11{IR[4]}},  IR[4:0]};
    wire [15:0] i6  = {{10{IR[5]}},  IR[5:0]};
    wire [15:0] i9  = {{7{IR[8]}},   IR[8:0]};
    wire [15:0] i11 = {{5{IR[10]}},  IR[10:0]};

    wire [15:0] rA = R[IR[8:6]];         // SR1, or MISC/XGFX operand A
    wire [15:0] rB = R[IR[5:3]];         // MISC/XGFX operand B
    wire [15:0] rC = R[IR[2:0]];         // SR2, or MISC/XGFX operand C
    wire [15:0] rD = R[IR[11:9]];        // ST source register
    wire [15:0] r1 = R[1];

    wire [15:0] ea      = rA + i6;       // LD / ST effective address
    wire        ea_ram  = ~ea[15];
    wire        ea_null = (ea < 16'd4);
    wire        ea_fb   = ea[15] && (ea[14:0] < 15'd4800);
    wire        ea_txt  = (ea >= 16'hA000) && (ea < 16'hA7D0);     // text memory
    wire [15:0] lea_val = PC + i9;       // PC is already PC+1 in EXEC

    wire        sp_low   = (SP <= 16'h4000);   // push would overflow
    wire        sp_empty = (SP >= 16'h7FFF);   // pop would underflow
    wire ret_bad = ANOM_ENGINE && (sdepth == 16'd0 ||
                   (sdepth <= SHADOW_DEPTH && shadow_top != ram_rdata));
    wire chk_low   = ANOM_ENGINE && sp_low;     // guards switched off when the engine is left out
    wire chk_empty = ANOM_ENGINE && sp_empty;

    wire br_take = (IR[11] & FLAGS[2]) | (IR[10] & FLAGS[3]) |
                   (IR[9]  & ~FLAGS[2] & ~FLAGS[3]);

    // ------------------------------------------------------------------
    //  ALU
    // ------------------------------------------------------------------
    reg  [3:0]  alu_op;
    reg  [15:0] alu_a, alu_b;
    wire [15:0] alu_y;
    wire [3:0]  alu_flags;

    always @* begin
        alu_op = op;                     // opcodes 0-7 are ALU ops directly
        alu_a  = rA;
        alu_b  = imf ? i5 : rC;
        if (op == OP_MISC && dr == M_CMP) begin alu_op = ALU_SUB; alu_a = rA; alu_b = rB; end
        if (op == OP_MISC && dr == M_MUL) begin alu_op = ALU_MUL; alu_a = rB; alu_b = rC; end
    end

    alu u_alu (.op(alu_op), .a(alu_a), .b(alu_b), .y(alu_y), .flags(alu_flags));

    function [3:0] lflags;               // Z and N only
        input [15:0] v;
        lflags = {(v == 16'd0), v[15], 2'b00};
    endfunction

    // ------------------------------------------------------------------
    //  Graphics geometry
    // ------------------------------------------------------------------
    wire [15:0] gx = (dr == X_PEEK) ? rB : rA;
    wire [15:0] gy = (dr == X_PEEK) ? rC : rB;
    wire        g_in    = (gx < 16'd160) && (gy < 16'd120);
    wire [12:0] g_addr  = {gy[6:0], 5'd0} + {2'd0, gy[6:0], 3'd0} + {7'd0, gx[7:2]};  // y*40 + x/4
    wire [3:0]  g_shift = {~gx[1:0], 2'b00};                                         // (3 - x%4) * 4
    wire        t_in    = (rA < 16'd40) && (rB < 16'd30);
    wire [12:0] t_addr  = {1'b0, rB[4:0], 7'd0} + {3'd0, rB[4:0], 5'd0} + {7'd0, rA[5:0]}; // ty*160 + tx

    wire [3:0]  peek_nib = fb_rdata >> gshift;     // low 4 bits after the shift

    wire [15:0] lfsr_next = {1'b0, lfsr[15:1]} ^ (lfsr[0] ? 16'hB400 : 16'h0000);

    // ------------------------------------------------------------------
    //  PRINT_INT: powers of ten
    // ------------------------------------------------------------------
    reg [15:0] p10;
    always @* begin
        case (pidx)
            3'd0: p10 = 16'd10000;
            3'd1: p10 = 16'd1000;
            3'd2: p10 = 16'd100;
            3'd3: p10 = 16'd10;
            default: p10 = 16'd1;
        endcase
    end

    // ------------------------------------------------------------------
    //  Memory-mapped I/O read value
    // ------------------------------------------------------------------
    reg [15:0] io_val;
    always @* begin
        case (ea)
            16'hFF00: io_val = {10'd0, leds};
            16'hFF01: io_val = {12'd0, buttons};
            16'hFF02: io_val = key_in;
            16'hFF03: io_val = frame;
            16'hFF04: io_val = cyc[15:0];
            16'hFF05: io_val = cyc_hi;
            16'hFF06: io_val = trap_vec;
            16'hFF07: io_val = tr_pc;
            16'hFF08: io_val = {13'd0, tr_code};
            16'hFF09: io_val = tr_sp;
            16'hFF0A: io_val = tr_ir;
            16'hFF0B: io_val = {12'd0, tr_flags};
            16'hFF10: io_val = hist[0];
            16'hFF11: io_val = hist[1];
            16'hFF12: io_val = hist[2];
            16'hFF13: io_val = hist[3];
            16'hFF14: io_val = hist[4];
            16'hFF15: io_val = hist[5];
            16'hFF16: io_val = hist[6];
            16'hFF17: io_val = hist[7];
            default:  io_val = 16'd0;
        endcase
    end

    // ------------------------------------------------------------------
    //  Memory bus: which address each state puts on RAM / framebuffer
    // ------------------------------------------------------------------
    always @* begin
        ram_addr = PC[14:0];  ram_wdata = 16'd0;  ram_we = 1'b0;
        fb_addr  = 13'd0;     fb_wdata  = 16'd0;  fb_we  = 1'b0;
        txt_addr = ea[10:0];  txt_wdata = rD;     txt_we = 1'b0;
        case (state)
            S_FETCH: ram_addr = PC[14:0];
            S_EXEC: begin
                case (op)
                    OP_LD: begin
                        ram_addr = ea[14:0];
                        fb_addr  = ea[12:0];
                    end
                    OP_ST: begin
                        ram_addr  = ea[14:0];  ram_wdata = rD;  ram_we = ea_ram & ~ea_null;
                        fb_addr   = ea[12:0];  fb_wdata  = rD;  fb_we  = ea_fb;
                        txt_we    = ea_txt;
                    end
                    OP_CALL: begin
                        ram_addr = SP[14:0] - 15'd1;  ram_wdata = PC;  ram_we = ~chk_low;
                    end
                    OP_MISC: begin
                        if (dr == M_PUSH) begin
                            ram_addr = SP[14:0] - 15'd1;  ram_wdata = rB;  ram_we = ~chk_low;
                        end else if (dr == M_POP || dr == M_RET) begin
                            ram_addr = SP[14:0];
                        end
                    end
                    OP_SYS: begin
                        if (dr == X_PLOT || dr == X_PEEK) fb_addr = g_addr;
                    end
                    default: ;
                endcase
            end
            S_PLOT: begin
                fb_addr  = gaddr;
                fb_we    = 1'b1;
                fb_wdata = (fb_rdata & ~(16'h000F << gshift)) | ({12'd0, gcol} << gshift);
            end
            S_TILE:    begin fb_addr = gaddr;  fb_we = 1'b1;  fb_wdata = gword; end
            S_CLS:     begin fb_addr = cnt;    fb_we = 1'b1;  fb_wdata = gword; end
            S_PUTS_RD: ram_addr = pptr[14:0];
            default: ;
        endcase
    end

    assign out_valid = (state == S_OUT) || (state == S_PUTS_OUT) ||
                       (state == S_PI_SIGN) || (state == S_PI_OUT);
    assign in_ack    = (state == S_GETC) && in_valid;

    // ------------------------------------------------------------------
    //  The control unit: one state machine for every instruction
    // ------------------------------------------------------------------
`define DONE      begin retire <= 1'b1; state <= S_FETCH; end
`define STOP      begin retire <= 1'b1; halted <= 1'b1; state <= S_HALT; end
`define FATAL(c)  begin retire <= 1'b1; halted <= 1'b1; fatal <= 1'b1; state <= S_HALT; if (anom == 3'd0) anom <= (c); end
`define WR(r, v)  if ((r) != 3'd0) R[r] <= (v);
// a trap: cancel the instruction at address pc (word iw), go to the OS handler
`define TRAP(c, pc, iw) begin retire <= 1'b1; anom <= (c); tr_pc <= (pc); tr_code <= (c); tr_sp <= SP; tr_ir <= (iw); tr_flags <= FLAGS; hist_frz <= 1'b1; SP <= 16'h7FFF; sdepth <= 16'd0; PC <= trap_vec; trap_vec <= 16'd0; state <= S_FETCH; end
// a fault: trap if armed, otherwise stop (as before)
`define FAULT(c)  if (armed) `TRAP(c, retire_pc, IR) else `FATAL(c)

    integer k;
    always @(posedge clk) begin
        retire <= 1'b0;
        key_rd <= 1'b0;
        if (rst) begin
            for (k = 0; k < 8; k = k + 1) R[k] <= 16'd0;
            PC <= 16'h0004;  SP <= 16'h7FFF;  IR <= 16'd0;  FLAGS <= 4'd0;
            state <= S_FETCH;  halted <= 1'b0;  fatal <= 1'b0;
            leds <= 6'd0;  lfsr <= 16'hACE1;  frame <= 16'd0;  cyc <= 32'd0;  cyc_hi <= 16'd0;
            retire_pc <= 16'd0;  out_data <= 8'd0;
            pptr <= 0; pval <= 0; pidx <= 0; pdig <= 0; pstart <= 0;
            gaddr <= 0; gword <= 0; gcol <= 0; gshift <= 0; cnt <= 0;
            anom <= 3'd0;  sdepth <= 16'd0;
            trap_vec <= 16'd0; tr_pc <= 16'd0; tr_sp <= 16'd0; tr_ir <= 16'd0; tr_code <= 3'd0; tr_flags <= 4'd0;
            hist_frz <= 1'b0;
            for (k = 0; k < 8; k = k + 1) hist[k] <= 16'd0;
        end else begin
            cyc <= cyc + 32'd1;
            if (retire && !hist_frz) begin          // the last 8 finished instructions
                for (k = 0; k < 7; k = k + 1) hist[k] <= hist[k + 1];
                hist[7] <= retire_pc;
            end
            if (!VSYNC_SIM && frame_tick) frame <= frame + 16'd1;

            case (state)
            // ---------------- fetch and decode ----------------
            S_FETCH:  if (go) state <= S_DECODE;      // RAM is reading mem[PC]
            S_DECODE: begin
                IR <= ram_rdata;
                retire_pc <= PC;
                if (armed && (PC < 16'd4 || PC[15]))
                    `TRAP(3'd3, PC, ram_rdata)                    // INVALID_JUMP, trapped before it runs
                else begin
                    anom <= (ANOM_ENGINE && (PC < 16'd4 || PC[15])) ? 3'd3 : 3'd0;   // INVALID_JUMP: code outside RAM
                    PC <= PC + 16'd1;
                    state <= S_EXEC;
                end
            end

            // ---------------- execute ----------------
            S_EXEC: begin
                case (op)
                4'h0, 4'h1, 4'h2, 4'h3, 4'h4, 4'h5, 4'h6, 4'h7: begin  // ALU
                    `WR(dr, alu_y)
                    FLAGS <= alu_flags;
                    `DONE
                end
                OP_LD: if (armed && ea_null) `TRAP(3'd4, retire_pc, IR)   // NULL_ADJACENT_DEREF, trapped
                else begin
                    if (ANOM_ENGINE && ea_null && anom == 3'd0) anom <= 3'd4;  // NULL_ADJACENT_DEREF
                    if (ea_ram)     state <= S_LDR;
                    else if (ea_fb) state <= S_LDF;
                    else if (ea_txt) state <= S_LDT;
                    else begin
                        `WR(dr, io_val)
                        FLAGS <= lflags(io_val);
                        if (ea == 16'hFF04) cyc_hi <= cyc[31:16];
                        if (ea == 16'hFF02) key_rd <= 1'b1;        // reading KEY takes the key
                        `DONE
                    end
                end
                OP_ST: if (armed && ea_null) `TRAP(3'd4, retire_pc, IR)
                else begin
                    if (ANOM_ENGINE && ea_null && anom == 3'd0) anom <= 3'd4;  // NULL_ADJACENT_DEREF (write blocked)
                    if (ea == 16'hFF00) leds <= rD[5:0];
                    if (ea == 16'hFF06) begin trap_vec <= rD; hist_frz <= 1'b0; end   // arm the trap
                    `DONE
                end
                OP_LEA: begin
                    `WR(dr, lea_val)
                    FLAGS <= lflags(lea_val);
                    `DONE
                end
                OP_BR: begin
                    if (br_take) PC <= PC + i9;
                    `DONE
                end
                OP_JMP: begin
                    PC <= rA;
                    `DONE
                end
                OP_CALL: begin
                    if (chk_low) `FAULT(3'd1)
                    else begin
                        SP <= SP - 16'd1;
                        if (sdepth < SHADOW_DEPTH) shadow[sdepth[4:0]] <= PC;   // shadow copy
                        sdepth <= sdepth + 16'd1;
                        PC <= IR[11] ? (PC + i11) : rA;
                        `DONE
                    end
                end
                OP_MISC: begin
                    case (dr)
                    M_RET:  if (chk_empty) `FAULT(3'd2) else state <= S_RET;
                    M_PUSH: if (chk_low) `FAULT(3'd1) else begin SP <= SP - 16'd1; `DONE end
                    M_POP:  if (chk_empty) `FAULT(3'd2) else state <= S_POP;
                    M_HALT: `STOP
                    M_NOP:  `DONE
                    M_CMP:  begin FLAGS <= alu_flags; `DONE end
                    M_MOV:  begin `WR(IR[8:6], rB) FLAGS <= lflags(rB); `DONE end
                    default: begin `WR(IR[8:6], alu_y) FLAGS <= alu_flags; `DONE end // MUL
                    endcase
                end
                default: begin  // OP_SYS: traps and XGFX graphics
                    case (dr)
                    X_SYS: begin
                        case (IR[7:0])
                        8'h00: begin out_data <= r1[7:0]; state <= S_OUT; end        // PUTC
                        8'h01: state <= S_GETC;                                     // GETC
                        8'h02: begin pptr <= r1; state <= S_PUTS_RD; end            // PUTS
                        8'h03: `STOP                                                // HALT
                        8'h04: begin                                                // PRINT_INT
                            pidx <= 3'd0; pdig <= 4'd0; pstart <= 1'b0;
                            if (r1[15]) begin pval <= 16'd0 - r1; out_data <= 8'h2D; state <= S_PI_SIGN; end
                            else        begin pval <= r1;                             state <= S_PI_DIG;  end
                        end
                        default: `DONE
                        endcase
                    end
                    X_PLOT: if (g_in) begin
                                gaddr <= g_addr; gshift <= g_shift; gcol <= rC[3:0]; state <= S_PLOT;
                            end else `DONE
                    X_PEEK: if (g_in) begin
                                gshift <= g_shift; state <= S_PEEK;
                            end else begin
                                `WR(IR[8:6], 16'd0) FLAGS <= 4'b1000; `DONE
                            end
                    X_TILE: if (t_in) begin
                                gaddr <= t_addr; gword <= {4{rC[3:0]}}; cnt <= 13'd0; state <= S_TILE;
                            end else `DONE
                    X_CLS:  begin gword <= {4{rA[3:0]}}; cnt <= 13'd0; state <= S_CLS; end
                    X_VSYNC: if (VSYNC_SIM) begin frame <= frame + 16'd1; `DONE end
                             else state <= S_VSYNC;
                    X_RAND: begin
                        lfsr <= lfsr_next;
                        `WR(IR[8:6], lfsr_next)
                        FLAGS <= lflags(lfsr_next);
                        `DONE
                    end
                    default: `DONE   // 111 reserved = NOP
                    endcase
                end
                endcase
            end

            // ---------------- second steps ----------------
            S_LDR: begin `WR(dr, ram_rdata) FLAGS <= lflags(ram_rdata); `DONE end
            S_LDF: begin `WR(dr, fb_rdata)  FLAGS <= lflags(fb_rdata);  `DONE end
            S_LDT: begin `WR(dr, txt_rdata) FLAGS <= lflags(txt_rdata); `DONE end
            S_RET: begin
                SP <= SP + 16'd1;
                if (ret_bad) `FAULT(3'd6)                       // RETURN_MISMATCH
                else begin
                    PC <= ram_rdata;
                    sdepth <= sdepth_m1;
                    `DONE
                end
            end
            S_POP: begin `WR(IR[8:6], ram_rdata) SP <= SP + 16'd1; `DONE end

            S_OUT:  if (out_ready) `DONE
            S_GETC: if (in_valid) begin `WR(3'd1, {8'd0, in_data}) `DONE end

            S_PUTS_RD:  if (pptr[15]) `DONE else state <= S_PUTS_CHK;
            S_PUTS_CHK: if (ram_rdata == 16'd0) `DONE
                        else begin out_data <= ram_rdata[7:0]; pptr <= pptr + 16'd1; state <= S_PUTS_OUT; end
            S_PUTS_OUT: if (out_ready) state <= S_PUTS_RD;

            S_PI_SIGN: if (out_ready) state <= S_PI_DIG;
            S_PI_DIG: begin
                if (pval >= p10) begin
                    pval <= pval - p10;
                    pdig <= pdig + 4'd1;
                end else if (pdig != 4'd0 || pstart || pidx == 3'd4) begin
                    out_data <= 8'h30 + {4'd0, pdig};
                    pstart   <= 1'b1;
                    state    <= S_PI_OUT;
                end else begin
                    pidx <= pidx + 3'd1;          // skip a leading zero
                end
            end
            S_PI_OUT: if (out_ready) begin
                if (pidx == 3'd4) `DONE
                else begin pidx <= pidx + 3'd1; pdig <= 4'd0; state <= S_PI_DIG; end
            end

            S_PLOT: `DONE                                   // write happens this clock
            S_PEEK: begin
                `WR(IR[8:6], {12'd0, peek_nib})
                FLAGS <= lflags({12'd0, peek_nib});
                `DONE
            end
            S_TILE: begin
                gaddr <= gaddr + 13'd40;
                cnt   <= cnt + 13'd1;
                if (cnt == 13'd3) `DONE
            end
            S_CLS: begin
                cnt <= cnt + 13'd1;
                if (cnt == 13'd4799) `DONE
            end
            S_VSYNC: if (frame_tick) `DONE

            default: ;   // S_HALT: stay here
            endcase
        end
    end

`undef DONE
`undef STOP
`undef FATAL
`undef WR

endmodule
