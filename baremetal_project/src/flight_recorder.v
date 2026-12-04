// ============================================================================
//  flight_recorder.v - the CPU's "black box" (Section 8)
//  Like an aeroplane's flight recorder, it keeps writing the last 1024
//  instructions the CPU finished (PC, instruction word, anomaly code) into
//  its own memory, round and round. When the program crashes or halts the
//  recording stops by itself, so the laptop can read out what led to it,
//  even if the program wiped all of RAM.
//
//  Laptop sends 0x88 (DUMP)  ->  board sends:
//      0x94, count (3 bytes: 0x80 | nibble, high first),
//      count entries of 9 bytes each (0x80 | nibble): PC(4) IR(4) ANOMALY(1),
//      oldest first, then 0x95.
//  Cleared at power-on and whenever a new program is loaded.
// ============================================================================
`timescale 1ns/1ps
module flight_recorder (
    input  wire        clk,
    input  wire        rst,          // clears the recording
    // from the CPU
    input  wire        retire,
    input  wire [15:0] retire_pc,
    input  wire [15:0] retire_ir,
    input  wire [2:0]  retire_anom,
    input  wire        hold,         // 1 = after a trap: keep the crash (the faulting
                                     //     instruction is still recorded, nothing after it)
    // dump request and byte output
    input  wire        dump,         // one clock: 0x88 received
    output wire        busy,         // 1 = sending
    output wire        out_valid,
    output wire [7:0]  out_data,
    input  wire        out_ack
);
    (* ram_style = "block" *) reg [35:0] mem [0:1023] /* synthesis syn_ramstyle = "block_ram" */;
    reg [9:0]  wptr;                 // next entry to write
    reg [10:0] count;                // entries stored (0..1024)

    // ---- dump state ----
    localparam D_IDLE = 3'd0, D_HEAD = 3'd1, D_CNT = 3'd2, D_READ = 3'd3, D_WAIT = 3'd4,
               D_ENTRY = 3'd5, D_TAIL = 3'd6;
    reg [2:0]  st;
    reg [1:0]  ci;                   // count nibble index
    reg [10:0] left;                 // entries still to send
    reg [9:0]  rptr;
    reg [35:0] rdata, sh;
    reg [3:0]  ni;                   // nibble index inside an entry (0..8)

    assign busy      = (st != D_IDLE);
    assign out_valid = (st == D_HEAD) || (st == D_CNT) || (st == D_ENTRY) || (st == D_TAIL);
    assign out_data  = (st == D_HEAD) ? 8'h94 :
                       (st == D_TAIL) ? 8'h95 :
                       (st == D_CNT)  ? {4'h8, (ci == 2'd0) ? {1'b0, count[10:8]} :
                                               (ci == 2'd1) ? count[7:4] : count[3:0]} :
                                        {4'h8, sh[35:32]};

    // recording (paused while a dump is being sent)
    wire rec_we = retire && !busy && !rst && (!hold || retire_anom != 3'd0);
    always @(posedge clk) begin                      // the memory itself: no reset
        if (rec_we) mem[wptr] <= {retire_pc, retire_ir, 1'b0, retire_anom};
        rdata <= mem[rptr];
    end
    always @(posedge clk) begin
        if (rst) begin
            wptr <= 10'd0;  count <= 11'd0;
        end else if (rec_we) begin
            wptr <= wptr + 10'd1;
            if (count != 11'd1024) count <= count + 11'd1;
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            st <= D_IDLE;  ci <= 2'd0;  left <= 11'd0;  rptr <= 10'd0;  sh <= 36'd0;  ni <= 4'd0;
        end else case (st)
            D_IDLE: if (dump) begin
                        st   <= D_HEAD;
                        left <= count;
                        rptr <= (count == 11'd1024) ? wptr : 10'd0;   // oldest entry
                    end
            D_HEAD: if (out_ack) begin st <= D_CNT; ci <= 2'd0; end
            D_CNT:  if (out_ack) begin
                        if (ci == 2'd2) st <= (left == 11'd0) ? D_TAIL : D_READ;
                        ci <= ci + 2'd1;
                    end
            D_READ: st <= D_WAIT;                                  // memory needs one clock
            D_WAIT: begin sh <= rdata; ni <= 4'd0; st <= D_ENTRY; end
            D_ENTRY: if (out_ack) begin
                        if (ni == 4'd8) begin
                            left <= left - 11'd1;
                            rptr <= rptr + 10'd1;
                            st   <= (left == 11'd1) ? D_TAIL : D_READ;
                        end
                        sh <= {sh[31:0], 4'h0};
                        ni <= ni + 4'd1;
                    end
            D_TAIL: if (out_ack) st <= D_IDLE;
            default: st <= D_IDLE;
        endcase
    end
endmodule
