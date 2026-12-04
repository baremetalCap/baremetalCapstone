// ============================================================================
//  uart_rx.v - receives bytes from a serial line (8N1).
//  Waits for a start bit, then samples each bit in its middle.
//  'valid' is 1 for one clock when a byte has arrived in 'data'.
// ============================================================================
`timescale 1ns/1ps
module uart_rx #(
    parameter CLKS_PER_BIT = 234
)(
    input  wire       clk,
    input  wire       rst,
    input  wire       rx,
    output reg  [7:0] data,
    output reg        valid
);
    localparam IDLE = 2'd0, START = 2'd1, BITS = 2'd2, STOP = 2'd3;

    reg        r1 = 1'b1, r2 = 1'b1;    // two flip-flops: make the outside signal safe to use
    reg [1:0]  state;
    reg [15:0] cnt;
    reg [2:0]  bitn;

    always @(posedge clk) begin
        r1 <= rx;
        r2 <= r1;
        valid <= 1'b0;
        if (rst) begin
            state <= IDLE;  cnt <= 16'd0;  bitn <= 3'd0;  data <= 8'd0;
        end else begin
            case (state)
            IDLE:  if (!r2) begin state <= START; cnt <= 16'd0; end
            START: if (cnt == CLKS_PER_BIT / 2 - 1) begin       // middle of the start bit
                       cnt <= 16'd0;
                       if (!r2) begin state <= BITS; bitn <= 3'd0; end
                       else      state <= IDLE;                  // just a glitch
                   end else cnt <= cnt + 16'd1;
            BITS:  if (cnt == CLKS_PER_BIT - 1) begin            // middle of a data bit
                       cnt  <= 16'd0;
                       data <= {r2, data[7:1]};                  // least significant bit first
                       if (bitn == 3'd7) state <= STOP;
                       else bitn <= bitn + 3'd1;
                   end else cnt <= cnt + 16'd1;
            STOP:  if (cnt == CLKS_PER_BIT - 1) begin            // middle of the stop bit
                       valid <= r2;                              // good byte only if stop bit is 1
                       state <= IDLE;
                   end else cnt <= cnt + 16'd1;
            endcase
        end
    end
endmodule
