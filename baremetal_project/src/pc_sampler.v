`timescale 1ns/1ps
// ============================================================================
//  pc_sampler.v - the profiler's eye on the board (OS 1.2, dashboard X-ray)
//
//  0x89 from the laptop switches it on, 0x8A (or a reset) switches it off.
//  While on, every 16384 clock cycles (about 1650 times a second at 27 MHz)
//  it takes the address of the instruction the CPU has just finished and
//  sends it to the laptop as 5 bytes:  0x96, then the address as 4 nibbles
//  (0x80 + nibble, high nibble first), like the other packets.
//  The dashboard counts the samples per address: where the samples pile up is
//  where the program spends its time - while the CPU runs at full speed.
//
//  It has the lowest priority on the UART (with the CPU's own text): a sample
//  is only started when nothing else is being sent. If another packet starts in
//  the middle, the dashboard simply drops the broken sample.
// ============================================================================
module pc_sampler (
    input  wire        clk,
    input  wire        rst,
    input  wire        cmd_valid,    // a byte from the laptop
    input  wire [7:0]  cmd,
    input  wire [15:0] pc,           // address of the last finished instruction
    input  wire        line_free,    // nothing else is sending
    output wire        busy,         // sending a sample
    output wire [7:0]  data,
    input  wire        ack,          // the UART took the byte
    output reg         on
);
    reg [13:0] tick;                 // 16384-cycle timer
    reg [15:0] sample;
    reg [2:0]  left;                 // bytes still to send (5 .. 0)

    assign busy = (left != 3'd0);
    assign data = (left == 3'd5) ? 8'h96 :
                  (left == 3'd4) ? {4'h8, sample[15:12]} :
                  (left == 3'd3) ? {4'h8, sample[11:8]}  :
                  (left == 3'd2) ? {4'h8, sample[7:4]}   : {4'h8, sample[3:0]};

    always @(posedge clk) begin
        if (rst) begin
            on <= 1'b0;  tick <= 14'd0;  sample <= 16'd0;  left <= 3'd0;
        end else begin
            if (cmd_valid && cmd == 8'h89) on <= 1'b1;
            if (cmd_valid && cmd == 8'h8A) on <= 1'b0;
            tick <= tick + 14'd1;
            if (busy) begin
                if (ack) left <= left - 3'd1;
            end else if (on && tick == 14'd0 && line_free) begin
                sample <= pc;
                left   <= 3'd5;
            end
        end
    end
endmodule
