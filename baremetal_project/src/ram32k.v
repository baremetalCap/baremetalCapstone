// ============================================================================
//  ram32k.v - main memory: 32768 words x 16 bits = 64 KB (block RAM)
//  One port. Reads take one clock: the address given on one clock edge
//  appears on dout after that edge.
//  INIT_FILE: program to preload (hex, one word per line, starting at 0).
// ============================================================================
`timescale 1ns/1ps
module ram32k #(
    parameter INIT_FILE = ""
)(
    input  wire        clk,
    input  wire [14:0] addr,
    input  wire [15:0] din,
    input  wire        we,
    output reg  [15:0] dout
);
    (* ram_style = "block" *) reg [15:0] mem [0:32767] /* synthesis syn_ramstyle = "block_ram" */;

`ifdef SIM
    integer i;
    initial for (i = 0; i < 32768; i = i + 1) mem[i] = 16'd0;   // simulator: start from zeros like the FPGA
`endif
    initial if (INIT_FILE != "") $readmemh(INIT_FILE, mem);

    always @(posedge clk) begin
        if (we) mem[addr] <= din;
        dout <= mem[addr];
    end
endmodule
