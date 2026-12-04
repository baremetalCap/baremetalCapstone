// ============================================================================
//  uart_tx.v - sends one byte at a time on a serial line (8 data bits,
//  no parity, 1 stop bit: "8N1"). Idle line = 1.
//  CLKS_PER_BIT = clock / baud rate. 27 MHz / 115200 = 234.
// ============================================================================
`timescale 1ns/1ps
module uart_tx #(
    parameter CLKS_PER_BIT = 234
)(
    input  wire       clk,
    input  wire       rst,
    input  wire [7:0] data,
    input  wire       valid,     // 1 = please send data
    output wire       ready,     // 1 = free to take a byte this clock
    output reg        tx         // the serial wire
);
    reg [9:0]  shift;            // stop bit, 8 data bits, start bit
    reg [3:0]  bitn;             // which of the 10 bits is on the wire
    reg [15:0] cnt;              // clocks spent on the current bit
    reg        busy;

    assign ready = ~busy;

    always @(posedge clk) begin
        if (rst) begin
            tx <= 1'b1;  busy <= 1'b0;  cnt <= 16'd0;  bitn <= 4'd0;  shift <= 10'h3FF;
        end else if (!busy) begin
            tx <= 1'b1;
            if (valid) begin
                shift <= {1'b1, data, 1'b0};
                tx    <= 1'b0;                  // start bit
                busy  <= 1'b1;
                cnt   <= 16'd0;
                bitn  <= 4'd0;
            end
        end else if (cnt == CLKS_PER_BIT - 1) begin
            cnt <= 16'd0;
            if (bitn == 4'd9) begin
                busy <= 1'b0;                   // stop bit finished
                tx   <= 1'b1;
            end else begin
                bitn  <= bitn + 4'd1;
                shift <= {1'b1, shift[9:1]};
                tx    <= shift[1];              // next bit, least significant first
            end
        end else begin
            cnt <= cnt + 16'd1;
        end
    end
endmodule
