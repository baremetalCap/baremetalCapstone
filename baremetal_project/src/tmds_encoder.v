// ============================================================================
//  tmds_encoder.v - DVI/HDMI TMDS encoder for one colour channel (Section 7)
//  8 bits of colour -> 10 bits on the wire, following the DVI 1.0 standard:
//   1. "transition minimising": XOR or XNOR chain, whichever gives fewer
//      0/1 changes (bit 8 says which one was used)
//   2. "DC balancing": invert the word when needed so the line carries as
//      many 1s as 0s over time (bit 9 says if it was inverted)
//  Outside the picture (de = 0) one of four control words is sent instead;
//  on the blue channel they carry hsync and vsync.
//  Bit 0 of q is sent first.
// ============================================================================
`timescale 1ns/1ps
module tmds_encoder (
    input  wire       clk,
    input  wire       rst,
    input  wire [7:0] d,
    input  wire [1:0] c,          // control bits {c1, c0}
    input  wire       de,
    output reg  [9:0] q
);
    function [3:0] ones8(input [7:0] x);
        ones8 = x[0] + x[1] + x[2] + x[3] + x[4] + x[5] + x[6] + x[7];
    endfunction

    wire [3:0] n1d = ones8(d);
    wire use_xnor  = (n1d > 4'd4) || (n1d == 4'd4 && d[0] == 1'b0);

    wire [8:0] qm;
    assign qm[0] = d[0];
    genvar i;
    generate for (i = 1; i < 8; i = i + 1) begin : chain
        assign qm[i] = use_xnor ? ~(qm[i-1] ^ d[i]) : (qm[i-1] ^ d[i]);
    end endgenerate
    assign qm[8] = ~use_xnor;

    wire [3:0] n1q = ones8(qm[7:0]);
    wire signed [5:0] diff = $signed({2'b00, n1q}) - $signed(6'd4);   // (#1s - #0s) / 2
    reg  signed [5:0] cnt;                                             // running disparity / 2

    always @(posedge clk) begin
        if (rst) begin
            q <= 10'd0; cnt <= 6'sd0;
        end else if (!de) begin
            cnt <= 6'sd0;
            case (c)
                2'b00: q <= 10'b1101010100;
                2'b01: q <= 10'b0010101011;
                2'b10: q <= 10'b0101010100;
                default: q <= 10'b1010101011;
            endcase
        end else if (cnt == 0 || diff == 0) begin
            q   <= {~qm[8], qm[8], qm[8] ? qm[7:0] : ~qm[7:0]};
            cnt <= qm[8] ? cnt + diff : cnt - diff;
        end else if ((cnt > 0 && diff > 0) || (cnt < 0 && diff < 0)) begin
            q   <= {1'b1, qm[8], ~qm[7:0]};
            cnt <= cnt + (qm[8] ? 6'sd1 : 6'sd0) - diff;
        end else begin
            q   <= {1'b0, qm[8], qm[7:0]};
            cnt <= cnt - (qm[8] ? 6'sd0 : 6'sd1) + diff;
        end
    end
endmodule
