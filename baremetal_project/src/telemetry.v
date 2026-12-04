// ============================================================================
//  telemetry.v - the link between SAGA-16 and the live dashboard (Section 5)
// ----------------------------------------------------------------------------
//  Board -> laptop (one serial line, shared with normal text):
//    bytes 0x00-0x7F : normal text printed by the program (PUTC/PUTS/...)
//    byte  0x90      : start of a telemetry packet, followed by 42 bytes,
//                      each 0x80 + one 4-bit nibble, most significant first:
//                      PC(4) IR(4) R1..R7(28) SP(4) FLAGS(1) ANOMALY(1)
//  Laptop -> board:
//    bytes 0x00-0x7F : keys for the program (GETC)
//    0x81 TRACE ON   send a packet after every instruction (CPU waits for it)
//    0x82 TRACE OFF  full speed, no packets
//    0x83 PAUSE      stop before the next instruction
//    0x84 RUN        continue
//    0x85 STEP       run exactly one instruction (while paused)
//    0x86 RESET      restart the CPU at address 0x0004 (RAM keeps its contents)
// ============================================================================
`timescale 1ns/1ps
module telemetry (
    input  wire         clk,
    input  wire         rst,
    // commands from the laptop (already filtered: only bytes >= 0x80)
    input  wire         cmd_valid,
    input  wire [7:0]   cmd,
    // from the CPU
    input  wire         retire,
    input  wire [15:0]  retire_pc,
    input  wire [15:0]  retire_ir,
    input  wire [2:0]   retire_anom,
    input  wire         fetching,
    input  wire [111:0] dbg_regs,
    input  wire [15:0]  dbg_sp,
    input  wire [3:0]   dbg_flags,
    // to the CPU
    output wire         cpu_go,
    output wire         cpu_rst,
    // to the UART transmitter (packet bytes)
    output wire         pkt_valid,
    output wire [7:0]   pkt_data,
    input  wire         tx_ready,
    output wire         pkt_busy,
    // status
    output reg          trace_en,
    output reg          paused
);
    reg [167:0] shift;          // 42 nibbles waiting to be sent
    reg [5:0]   left;           // bytes still to send (43 = header + 42)
    reg         step_pending;
    reg [3:0]   rst_cnt;        // CPU reset pulse length

    assign pkt_busy  = (left != 6'd0);
    assign pkt_valid = pkt_busy;
    assign pkt_data  = (left == 6'd43) ? 8'h90 : {4'h8, shift[167:164]};

    // the CPU may start an instruction only when no packet is pending
    // and we are running (or one step was asked for)
    assign cpu_go  = !pkt_busy && !(retire && trace_en) && (!paused || step_pending);
    assign cpu_rst = (rst_cnt != 4'd0);

    always @(posedge clk) begin
        if (rst) begin
            shift <= 168'd0;  left <= 6'd0;  step_pending <= 1'b0;  rst_cnt <= 4'd0;
            trace_en <= 1'b0;  paused <= 1'b0;
        end else begin
            // ---- commands ----
            if (cmd_valid) begin
                case (cmd)
                    8'h81: trace_en <= 1'b1;
                    8'h82: trace_en <= 1'b0;
                    8'h83: paused   <= 1'b1;
                    8'h84: paused   <= 1'b0;
                    8'h85: step_pending <= 1'b1;
                    8'h86: rst_cnt  <= 4'd15;
                    default: ;
                endcase
            end
            if (rst_cnt != 4'd0) rst_cnt <= rst_cnt - 4'd1;

            // a step is used up when the CPU actually starts the instruction
            if (cpu_go && fetching && paused) step_pending <= 1'b0;

            // ---- packet: capture after each instruction ----
            if (retire && trace_en && !pkt_busy) begin
                shift <= {retire_pc, retire_ir, dbg_regs, dbg_sp, dbg_flags, 1'b0, retire_anom};
                left  <= 6'd43;
            end else if (pkt_busy && tx_ready) begin
                if (left != 6'd43) shift <= {shift[163:0], 4'h0};   // next nibble
                left <= left - 6'd1;
            end
        end
    end
endmodule
