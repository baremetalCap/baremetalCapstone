// ============================================================================
//  framebuffer.v - screen memory: 4800 words x 16 bits (160 x 120 pixels,
//  4 bits per pixel, 4 pixels per word, leftmost pixel in bits 15:12).
//  Port A: the CPU (read and write). Port B: the display (read only, Section 7).
//  Port A uses "normal" write mode: during a write, douta keeps its old value
//  (Gowin's true dual-port block RAM does not allow read-before-write mode,
//  error PA2122). The CPU always reads in a separate clock cycle, so this is safe.
// ============================================================================
`timescale 1ns/1ps
module framebuffer (
    input  wire        clka,
    input  wire [12:0] addra,
    input  wire [15:0] dina,
    input  wire        wea,
    output reg  [15:0] douta,
    input  wire        clkb,
    input  wire [12:0] addrb,
    output reg  [15:0] doutb
);
    (* ram_style = "block" *) reg [15:0] mem [0:4799] /* synthesis syn_ramstyle = "block_ram" */;

`ifdef SIM
    integer i;
    initial for (i = 0; i < 4800; i = i + 1) mem[i] = 16'd0;
`endif

    always @(posedge clka) begin
        if (wea) mem[addra] <= dina;
        else     douta <= mem[addra];
    end

    always @(posedge clkb) begin
        doutb <= mem[addrb];
    end
endmodule
