// ============================================================================
//  key_fifo.v - keyboard buffer (Section 10): up to 16 keys waiting.
//  Keys come from the laptop (UART) now; the PS/2 keyboard of Section 9 will
//  push into the same buffer later. GETC and the KEY register (0xFF02) both
//  take keys from the front, in the order they were typed.
// ============================================================================
`timescale 1ns/1ps
module key_fifo (
    input  wire       clk,
    input  wire       rst,
    input  wire       push,
    input  wire [7:0] din,
    input  wire       pop,
    output wire       have,          // 1 = at least one key waiting
    output wire [7:0] head           // the oldest key
);
    reg [7:0] mem [0:15];
    reg [3:0] rd, wr;
    reg [4:0] n;
    assign have = (n != 5'd0);
    assign head = mem[rd];
    wire do_pop  = pop && have;
    wire do_push = push && (n != 5'd16 || do_pop);      // a full buffer drops new keys
    always @(posedge clk) begin
        if (rst) begin
            rd <= 4'd0;  wr <= 4'd0;  n <= 5'd0;
        end else begin
            if (do_push) begin mem[wr] <= din; wr <= wr + 4'd1; end
            if (do_pop)  rd <= rd + 4'd1;
            n <= n + (do_push ? 5'd1 : 5'd0) - (do_pop ? 5'd1 : 5'd0);
        end
    end
endmodule
