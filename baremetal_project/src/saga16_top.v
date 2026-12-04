// ============================================================================
//  saga16_top.v - SAGA-16 on the Tang Primer 20K Dock (Section 10)
//  CPU (with anomaly engine + shadow stack) + 64 KB RAM + screen memory
//  + UART + telemetry + program loader + flight recorder
//  + HDMI output (640 x 480, 60 Hz; each SAGA-16 pixel is a 4 x 4 block).
//    Laptop -> board: keys (0x00-0x7F) go to GETC, commands (0x81-0x86) go to
//                     the telemetry unit, 0x87 starts the program loader,
//                     0x88 reads out the flight recorder.
//    Board -> laptop: program text, telemetry packets (0x90...), loader
//                     replies (0x91 OK, 0x92 error, 0x93 ready), flight
//                     recorder dump (0x94 ... 0x95).
//  At power-on: trace OFF, running uart_demo - the board behaves like Section 4.
// ============================================================================
module top #(
    parameter INIT_FILE    = "C:/Users/lenovo/Desktop/capstone/baremetal_project/src/os.hex",
    parameter CLKS_PER_BIT = 234,       // 27 MHz / 115200 baud
    parameter FRAME_DIV    = 450000,    // 27 MHz / 60 frames per second
    parameter TIMEOUT_BITS = 24,        // loader gives up after 2^24 clocks of silence
    parameter DEBOUNCE     = 19         // S0 must be held 2^19 clocks (19 ms) to restart the CPU
)(
    input  wire       clk,            // 27 MHz, pin H11
    input  wire       uart_rx,        // from the laptop, pin T13
    output wire       uart_tx,        // to the laptop,   pin M11
    output wire [5:0] led,            // LED0..LED5
    input  wire [3:0] btn_n,          // buttons S0..S3, 0 = pressed (S0 = restart the CPU)
    output wire       tmds_clk_p, tmds_clk_n,      // HDMI connector
    output wire [2:0] tmds_d_p, tmds_d_n
);
    // ---- power-on reset ----
    reg [16:0] por = 17'd0;
    wire por_rst = ~por[16];
    always @(posedge clk) if (!por[16]) por <= por + 17'd1;

    // ---- HDMI: clocks, picture timing, TMDS encoders, serializers ----
    wire        pclk, vlocked;
    wire [12:0] vid_addr;   wire [15:0] vid_data;
    wire [10:0] vtxt_addr;  wire [15:0] vtxt_data;
    wire [7:0]  vr, vg, vb; wire vhs, vvs, vde, vframe;
    wire [9:0]  tr, tg, tb;

    hdmi_phy u_phy (
        .clk27(clk), .pclk(pclk), .locked(vlocked),
        .tmds_r(tr), .tmds_g(tg), .tmds_b(tb),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n), .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n)
    );
    reg [2:0] prst = 3'b111;                          // pixel-clock reset until the PLL is locked
    always @(posedge pclk or negedge vlocked)
        if (!vlocked) prst <= 3'b111; else prst <= {prst[1:0], 1'b0};
    wire vrst = prst[2];

    video u_vid (
        .pclk(pclk), .rst(vrst), .fb_addr(vid_addr), .fb_data(vid_data),
        .txt_addr(vtxt_addr), .txt_data(vtxt_data),
        .r(vr), .g(vg), .b(vb), .hs(vhs), .vs(vvs), .de(vde), .frame_start(vframe)
    );
    tmds_encoder u_eb (.clk(pclk), .rst(vrst), .d(vb), .c({vvs, vhs}), .de(vde), .q(tb));
    tmds_encoder u_eg (.clk(pclk), .rst(vrst), .d(vg), .c(2'b00),      .de(vde), .q(tg));
    tmds_encoder u_er (.clk(pclk), .rst(vrst), .d(vr), .c(2'b00),      .de(vde), .q(tr));

    // ---- frame tick for VSYNC / FRAME: start of each picture's blanking ----
    // crosses from the 25.2 MHz pixel clock to the 27 MHz CPU clock with a
    // toggle + 3 flip-flops (safe for signals between unrelated clocks)
    reg ftog = 1'b0;
    always @(posedge pclk) if (vframe) ftog <= ~ftog;
    reg [2:0] fsync = 3'b000;
    always @(posedge clk) fsync <= {fsync[1:0], ftog};
    wire hdmi_tick = fsync[2] ^ fsync[1];
    // backup: if the PLL never locks, keep a 60 Hz tick so VSYNC cannot hang
    reg [18:0] fdiv = 19'd0;
    reg        div_tick = 1'b0;
    always @(posedge clk) begin
        div_tick <= (fdiv == FRAME_DIV - 1);
        fdiv <= (fdiv == FRAME_DIV - 1) ? 19'd0 : fdiv + 19'd1;
    end
    reg vlocked_s1 = 1'b0, vlocked_s2 = 1'b0;
    always @(posedge clk) begin vlocked_s1 <= vlocked; vlocked_s2 <= vlocked_s1; end
    wire frame_tick = vlocked_s2 ? hdmi_tick : div_tick;

    // ---- UART ----
    wire [7:0] rx_data;   wire rx_valid;
    wire       tx_ready;  wire tx_valid;  wire [7:0] tx_data;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst(por_rst), .rx(uart_rx), .data(rx_data), .valid(rx_valid)
    );
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst(por_rst), .data(tx_data), .valid(tx_valid), .ready(tx_ready), .tx(uart_tx)
    );

    // ---- program loader ----
    wire        ld_busy, ld_ram_we, ld_fb_we, ld_txt_we, ld_reply_valid;
    wire [14:0] ld_ram_addr;  wire [15:0] ld_ram_wdata;  wire [12:0] ld_fb_addr;
    wire [7:0]  ld_reply_data;
    wire        pkt_busy;
    wire        ld_reply_ack = ld_reply_valid & tx_ready & ~pkt_busy;

    loader #(.TIMEOUT_BITS(TIMEOUT_BITS)) u_ld (
        .clk(clk), .rst(por_rst), .rx_valid(rx_valid), .rx_data(rx_data), .busy(ld_busy),
        .ram_addr(ld_ram_addr), .ram_wdata(ld_ram_wdata), .ram_we(ld_ram_we),
        .fb_addr(ld_fb_addr), .fb_we(ld_fb_we), .txt_we(ld_txt_we),
        .reply_valid(ld_reply_valid), .reply_data(ld_reply_data), .reply_ack(ld_reply_ack)
    );

    // ---- buttons: S0 restarts the CPU, S1-S3 can be read at 0xFF01 ----
    reg [3:0] bs1 = 4'hF, bs2 = 4'hF;                  // two flip-flops: safe to read
    always @(posedge clk) begin bs1 <= btn_n; bs2 <= bs1; end
    wire [3:0] pressed = ~bs2;
    reg [DEBOUNCE:0] s0cnt = 0;
    always @(posedge clk) s0cnt <= pressed[0] ? (s0cnt[DEBOUNCE] ? s0cnt : s0cnt + 1'b1) : 0;
    wire s0_rst = s0cnt[DEBOUNCE];                     // held long enough: CPU restarts on release

    // ---- keyboard buffer: bytes below 0x80 from the laptop (not while loading) ----
    wire       in_ack, key_rd, key_have;
    wire [7:0] key_head;
    wire       cpu_rst;
    key_fifo u_keys (
        .clk(clk), .rst(por_rst | cpu_rst | ld_busy | s0_rst),
        .push(rx_valid & ~rx_data[7] & ~ld_busy), .din(rx_data),
        .pop(in_ack | key_rd), .have(key_have), .head(key_head)
    );

    // ---- the computer ----
    wire        out_valid;  wire [7:0] out_data;
    wire [5:0]  cpu_leds;
    wire        halted, fatal, retire, fetching, cpu_go, rec_hold;
    wire [15:0] retire_pc, retire_ir, dbg_sp;
    wire [2:0]  retire_anom;
    wire [111:0] dbg_regs;
    wire [3:0]  dbg_flags;
    wire        pkt_valid;  wire [7:0] pkt_data;
    wire        trace_en, paused;
    wire        rec_busy, rec_valid, rec_ack;  wire [7:0] rec_data;

    saga16_core #(.INIT_FILE(INIT_FILE), .VSYNC_SIM(0)) u_core (
        .clk(clk), .rst(por_rst | cpu_rst | ld_busy | s0_rst), .go(cpu_go),
        .out_valid(out_valid), .out_data(out_data), .out_ready(tx_ready & ~pkt_busy & ~ld_reply_valid & ~rec_busy & ~smp_busy),
        .in_valid(key_have), .in_data(key_head), .in_ack(in_ack),
        .leds(cpu_leds), .buttons({1'b0, pressed[3:1]}), .key_in(key_have ? {8'h80, key_head} : 16'd0), .key_rd(key_rd), .frame_tick(frame_tick),
        .vid_clk(pclk), .vid_addr(vid_addr), .vid_data(vid_data),
        .vid_txt_addr(vtxt_addr), .vid_txt_data(vtxt_data),
        .halted(halted), .fatal(fatal),
        .retire(retire), .retire_pc(retire_pc), .retire_ir(retire_ir),
        .retire_anom(retire_anom), .fetching(fetching), .rec_hold(rec_hold),
        .dbg_regs(dbg_regs), .dbg_sp(dbg_sp), .dbg_flags(dbg_flags),
        .ext_en(ld_busy), .ext_ram_addr(ld_ram_addr), .ext_ram_wdata(ld_ram_wdata), .ext_ram_we(ld_ram_we),
        .ext_fb_addr(ld_fb_addr), .ext_fb_we(ld_fb_we), .ext_txt_we(ld_txt_we)
    );

    // ---- telemetry for the dashboard ----
    telemetry u_tel (
        .clk(clk), .rst(por_rst),
        .cmd_valid(rx_valid & rx_data[7] & ~ld_busy), .cmd(rx_data),
        .retire(retire), .retire_pc(retire_pc), .retire_ir(retire_ir), .retire_anom(retire_anom),
        .fetching(fetching), .dbg_regs(dbg_regs), .dbg_sp(dbg_sp), .dbg_flags(dbg_flags),
        .cpu_go(cpu_go), .cpu_rst(cpu_rst),
        .pkt_valid(pkt_valid), .pkt_data(pkt_data), .tx_ready(tx_ready), .pkt_busy(pkt_busy),
        .trace_en(trace_en), .paused(paused)
    );

    // ---- flight recorder: the last 1024 instructions, read out with 0x88 ----
    flight_recorder u_rec (
        .clk(clk), .rst(por_rst | ld_busy),
        .retire(retire), .retire_pc(retire_pc), .retire_ir(retire_ir), .retire_anom(retire_anom),
        .hold(rec_hold),
        .dump(rx_valid & (rx_data == 8'h88) & ~ld_busy),
        .busy(rec_busy), .out_valid(rec_valid), .out_data(rec_data), .out_ack(rec_ack)
    );
    assign rec_ack = rec_valid & tx_ready & ~pkt_busy & ~ld_reply_valid;

    // ---- profiler: a sample of the PC every 16384 cycles while switched on (0x89 / 0x8A) ----
    wire       smp_busy, smp_on;
    wire [7:0] smp_data;
    wire       smp_ack = smp_busy & tx_ready & ~pkt_busy & ~ld_reply_valid & ~rec_busy;
    pc_sampler u_smp (
        .clk(clk), .rst(por_rst),
        .cmd_valid(rx_valid), .cmd(rx_data), .pc(retire_pc),
        .line_free(~pkt_busy & ~ld_reply_valid & ~rec_busy),
        .busy(smp_busy), .data(smp_data), .ack(smp_ack), .on(smp_on)
    );

    // the UART sends, in this order of priority: a telemetry packet, a loader
    // reply, the flight recorder dump, program text
    assign tx_valid = pkt_busy ? pkt_valid : ld_reply_valid ? 1'b1 : rec_busy ? rec_valid : smp_busy ? 1'b1 : out_valid;
    assign tx_data  = pkt_busy ? pkt_data  : ld_reply_valid ? ld_reply_data : rec_busy ? rec_data : smp_busy ? smp_data : out_data;

    assign led = ~cpu_leds;           // LEDs are active-low on this board
endmodule
