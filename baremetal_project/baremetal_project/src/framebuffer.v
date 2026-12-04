// ============================================================================
//  framebuffer.v - screen memory: 4800 words x 16 bits (160 x 120 pixels,
//  4 bits per pixel, 4 pixels per word, leftmost pixel in bits 15:12).
//  Port A: the CPU (read and write). Port B: the display (read only, Section 9).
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
        douta <= mem[addra];
    end

    always @(posedge clkb) begin
        doutb <= mem[addrb];
    end
endmodule
