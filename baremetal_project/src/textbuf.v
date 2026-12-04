// ============================================================================
//  textbuf.v - text memory (Section 10b): 80 x 25 = 2000 characters.
//  Each word: bits 7:0 = character, 11:8 = letter colour, 15:12 = background
//  colour (0 = see-through: the graphics show behind the letter).
//  The CPU sees it at 0xA000-0xA7CF; the video circuit draws it with an
//  8 x 16 font at the monitor's full 640 x 480 (rows 40-439).
//  Port A: CPU / loader ("normal" write mode, like framebuffer.v). Port B: video.
// ============================================================================
`timescale 1ns/1ps
module textbuf (
    input  wire        clka,
    input  wire [10:0] addra,
    input  wire [15:0] dina,
    input  wire        wea,
    output reg  [15:0] douta,
    input  wire        clkb,
    input  wire [10:0] addrb,
    output reg  [15:0] doutb
);
    (* ram_style = "block" *) reg [15:0] mem [0:2047] /* synthesis syn_ramstyle = "block_ram" */;
`ifdef SIM
    integer i;
    initial for (i = 0; i < 2048; i = i + 1) mem[i] = 16'd0;
`endif
    always @(posedge clka) begin
        if (wea) mem[addra] <= dina;
        else     douta <= mem[addra];
    end
    always @(posedge clkb) doutb <= mem[addrb];
endmodule
