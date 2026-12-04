// ============================================================================
//  saga16_core.v - the whole SAGA-16 computer without board-specific parts:
//  CPU + 64 KB RAM + framebuffer. The board's top file wraps this.
// ============================================================================
`timescale 1ns/1ps
module saga16_core #(
    parameter INIT_FILE = "",
    parameter VSYNC_SIM = 1
)(
    input  wire        clk,
    input  wire        rst,
    // console
    output wire        out_valid,
    output wire [7:0]  out_data,
    input  wire        out_ready,
    input  wire        in_valid,
    input  wire [7:0]  in_data,
    output wire        in_ack,
    // devices
    output wire [5:0]  leds,
    input  wire [3:0]  buttons,
    input  wire [15:0] key_in,
    input  wire        frame_tick,
    // display read port (Section 9)
    input  wire        vid_clk,
    input  wire [12:0] vid_addr,
    output wire [15:0] vid_data,
    // status
    output wire        halted,
    output wire        fatal,
    output wire        retire,
    output wire [15:0] retire_pc,
    output wire [15:0] retire_ir
);
    wire [14:0] ram_addr;  wire [15:0] ram_wdata, ram_rdata;  wire ram_we;
    wire [12:0] fb_addr;   wire [15:0] fb_wdata,  fb_rdata;   wire fb_we;

    saga16_cpu #(.VSYNC_SIM(VSYNC_SIM)) u_cpu (
        .clk(clk), .rst(rst),
        .ram_addr(ram_addr), .ram_wdata(ram_wdata), .ram_we(ram_we), .ram_rdata(ram_rdata),
        .fb_addr(fb_addr),   .fb_wdata(fb_wdata),   .fb_we(fb_we),   .fb_rdata(fb_rdata),
        .out_valid(out_valid), .out_data(out_data), .out_ready(out_ready),
        .in_valid(in_valid), .in_data(in_data), .in_ack(in_ack),
        .leds(leds), .buttons(buttons), .key_in(key_in), .frame_tick(frame_tick),
        .halted(halted), .fatal(fatal),
        .retire(retire), .retire_pc(retire_pc), .retire_ir(retire_ir)
    );

    ram32k #(.INIT_FILE(INIT_FILE)) u_ram (
        .clk(clk), .addr(ram_addr), .din(ram_wdata), .we(ram_we), .dout(ram_rdata)
    );

    framebuffer u_fb (
        .clka(clk), .addra(fb_addr), .dina(fb_wdata), .wea(fb_we), .douta(fb_rdata),
        .clkb(vid_clk), .addrb(vid_addr), .doutb(vid_data)
    );
endmodule
