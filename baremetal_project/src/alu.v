// ============================================================================
//  alu.v - SAGA-16 Arithmetic Logic Unit                       (Section 3)
// ----------------------------------------------------------------------------
//  Purely combinational: the outputs change as soon as the inputs change,
//  there is no clock. The CPU (Section 4) feeds it two numbers and an
//  operation code, and decides whether to keep the result and the flags.
//
//  Every flag-setting instruction in SAGA-16 rewrites ALL FOUR flags,
//  so the ALU always produces a full {Z,N,C,V} nibble:
//     ADD, SUB (and CMP) : Z N C V          (C = carry out; for SUB = borrow)
//     SHL, MUL           : Z N C, V = 0     (C = any bit lost above bit 15)
//     everything else    : Z N,   C = V = 0
//  These rules are copied exactly from sim/saga16_sim.c.
// ============================================================================
`timescale 1ns/1ps
module alu (
    input  wire [3:0]  op,      // which operation (see localparams below)
    input  wire [15:0] a,       // first operand  (SR1)
    input  wire [15:0] b,       // second operand (SR2 or immediate)
    output reg  [15:0] y,       // result
    output wire [3:0]  flags    // {Z, N, C, V}
);
    // Operation codes. 0-7 are the same numbers as the instruction opcodes,
    // so the decoder can pass opcode bits straight through for ALU instructions.
    localparam OP_ADD   = 4'd0,  OP_SUB = 4'd1,  OP_AND = 4'd2,  OP_OR  = 4'd3,
               OP_XOR   = 4'd4,  OP_NOT = 4'd5,  OP_SHL = 4'd6,  OP_SHR = 4'd7,
               OP_MUL   = 4'd8,  // MISC MUL
               OP_PASSB = 4'd9;  // y = b   (MOV, LD, LEA, PEEK, RAND reuse this for Z/N flags)

    // --- the "raw" results, computed in parallel, wider than 16 bits ---
    wire [16:0] sum  = {1'b0, a} + {1'b0, b};     // bit 16 = carry out
    wire [16:0] diff = {1'b0, a} - {1'b0, b};     // bit 16 = 1 when a < b (borrow)
    wire [31:0] shl  = {16'd0, a} << b[3:0];      // bits 31:16 = bits pushed out
    wire [31:0] prod = a * b;                     // 16 x 16 = 32-bit product

    reg c, v;   // carry and overflow for the current operation

    always @* begin
        c = 1'b0;
        v = 1'b0;
        case (op)
            OP_ADD: begin
                y = sum[15:0];
                c = sum[16];
                v = (a[15] == b[15]) && (y[15] != a[15]);   // +,+ gave - or -,- gave +
            end
            OP_SUB: begin
                y = diff[15:0];
                c = diff[16];
                v = (a[15] != b[15]) && (y[15] != a[15]);   // +,- gave - or -,+ gave +
            end
            OP_AND:   y = a & b;
            OP_OR:    y = a | b;
            OP_XOR:   y = a ^ b;
            OP_NOT:   y = ~a;
            OP_SHL: begin
                y = shl[15:0];
                c = |shl[31:16];                           // any 1 pushed out?
            end
            OP_SHR:   y = a >> b[3:0];                     // logical: zeros come in
            OP_MUL: begin
                y = prod[15:0];
                c = |prod[31:16];                          // product did not fit
            end
            OP_PASSB: y = b;
            default:  y = 16'd0;
        endcase
    end

    assign flags = { (y == 16'd0),   // Z
                     y[15],          // N
                     c,              // C
                     v };            // V
endmodule
