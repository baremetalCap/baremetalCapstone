// ============================================================================
//  saga16_core.v - the whole SAGA-16 computer without board-specific parts:
//  CPU + 64 KB RAM + framebuffer. The board's top file wraps this.
// ============================================================================
`timescale 1ns/1ps
module saga16_core #(
    parameter INIT_FILE = "",
    parameter VSYNC_SIM = 1,
    parameter ANOM_ENGINE = 1
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        go,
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
    output wire        key_rd,
    input  wire        frame_tick,
    // display read port (Section 9)
    input  wire        vid_clk,
    input  wire [12:0] vid_addr,
    output wire [15:0] vid_data,
    input  wire [10:0] vid_txt_addr,     // text memory, read by the video circuit
    output wire [15:0] vid_txt_data,
    // status
    output wire        halted,
    output wire        fatal,
    output wire        retire,
    output wire [15:0] retire_pc,
    output wire [15:0] retire_ir,
    output wire [2:0]  retire_anom,
    output wire        fetching,
    output wire        rec_hold,     // after a trap: the flight recorder keeps the crash
    output wire [111:0] dbg_regs,
    output wire [15:0] dbg_sp,
    output wire [3:0]  dbg_flags,
    // program loader (Section 6): when ext_en = 1 it writes the memories, not the CPU
    input  wire        ext_en,
    input  wire [14:0] ext_ram_addr,
    input  wire [15:0] ext_ram_wdata,
    input  wire        ext_ram_we,
    input  wire [12:0] ext_fb_addr,
    input  wire        ext_fb_we,
    input  wire        ext_txt_we        // loader clears the text memory too (address = ext_fb_addr)
);
    wire [10:0] txt_addr;  wire [15:0] txt_wdata, txt_rdata;  wire txt_we;
    wire [14:0] ram_addr;  wire [15:0] ram_wdata, ram_rdata;  wire ram_we;
    wire [12:0] fb_addr;   wire [15:0] fb_wdata,  fb_rdata;   wire fb_we;

    saga16_cpu #(.VSYNC_SIM(VSYNC_SIM), .ANOM_ENGINE(ANOM_ENGINE)) u_cpu (
        .clk(clk), .rst(rst), .go(go),
        .ram_addr(ram_addr), .ram_wdata(ram_wdata), .ram_we(ram_we), .ram_rdata(ram_rdata),
        .fb_addr(fb_addr),   .fb_wdata(fb_wdata),   .fb_we(fb_we),   .fb_rdata(fb_rdata),
        .out_valid(out_valid), .out_data(out_data), .out_ready(out_ready),
        .in_valid(in_valid), .in_data(in_data), .in_ack(in_ack),
        .leds(leds), .buttons(buttons), .key_in(key_in), .key_rd(key_rd), .frame_tick(frame_tick),
        .halted(halted), .fatal(fatal),
        .retire(retire), .retire_pc(retire_pc), .retire_ir(retire_ir),
        .retire_anom(retire_anom), .fetching(fetching), .rec_hold(rec_hold),
        .dbg_regs(dbg_regs), .dbg_sp(dbg_sp), .dbg_flags(dbg_flags),
        .txt_addr(txt_addr), .txt_wdata(txt_wdata), .txt_we(txt_we), .txt_rdata(txt_rdata)
    );

    ram32k #(.INIT_FILE(INIT_FILE)) u_ram (
        .clk(clk),
        .addr(ext_en ? ext_ram_addr  : ram_addr),
        .din (ext_en ? ext_ram_wdata : ram_wdata),
        .we  (ext_en ? ext_ram_we    : ram_we),
        .dout(ram_rdata)
    );

    framebuffer u_fb (
        .clka(clk),
        .addra(ext_en ? ext_fb_addr : fb_addr),
        .dina (ext_en ? 16'd0       : fb_wdata),
        .wea  (ext_en ? ext_fb_we   : fb_we),
        .douta(fb_rdata),
        .clkb(vid_clk), .addrb(vid_addr), .doutb(vid_data)
    );

    textbuf u_txt (
        .clka(clk),
        .addra(ext_en ? ext_fb_addr[10:0] : txt_addr),
        .dina (ext_en ? 16'd0             : txt_wdata),
        .wea  (ext_en ? ext_txt_we        : txt_we),
        .douta(txt_rdata),
        .clkb(vid_clk), .addrb(vid_txt_addr), .doutb(vid_txt_data)
    );
endmodule
