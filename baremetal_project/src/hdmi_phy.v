// ============================================================================
//  hdmi_phy.v - the Gowin-specific part of the HDMI output (Section 7)
//    rPLL      : 27 MHz -> 126 MHz serial clock  (27 x 14 / 3)
//    CLKDIV    : 126 MHz / 5 -> 25.2 MHz pixel clock
//    OSER10    : 10 bits per pixel clock out on one pin (both clock edges,
//                so 126 MHz x 2 = 252 Mbit/s per channel; D0 goes out first)
//    TLVDS_OBUF: turns each serial stream into a differential pair (+ and -)
//  Pins (tmds_d[0] = blue, [1] = green, [2] = red) follow Sipeed's own
//  Tang Primer 20K Dock HDMI example (dk_video.cst).
// ============================================================================
module hdmi_phy (
    input  wire       clk27,
    output wire       pclk,        // 25.2 MHz pixel clock for the video logic
    output wire       locked,      // 1 = clocks are stable
    input  wire [9:0] tmds_r, tmds_g, tmds_b,
    output wire       tmds_clk_p, tmds_clk_n,
    output wire [2:0] tmds_d_p, tmds_d_n
);
    wire fclk;
    wire gnd = 1'b0;

    rPLL u_pll (
        .CLKOUT(fclk), .LOCK(locked), .CLKOUTP(), .CLKOUTD(), .CLKOUTD3(),
        .RESET(gnd), .RESET_P(gnd), .CLKIN(clk27), .CLKFB(gnd),
        .FBDSEL(6'd0), .IDSEL(6'd0), .ODSEL(6'd0),
        .PSDA(4'd0), .DUTYDA(4'd0), .FDLY(4'd0)
    );
    defparam u_pll.FCLKIN = "27";
    defparam u_pll.DYN_IDIV_SEL = "false";
    defparam u_pll.IDIV_SEL = 2;           // 27 MHz / 3 = 9 MHz
    defparam u_pll.DYN_FBDIV_SEL = "false";
    defparam u_pll.FBDIV_SEL = 13;         // 9 MHz x 14 = 126 MHz
    defparam u_pll.DYN_ODIV_SEL = "false";
    defparam u_pll.ODIV_SEL = 8;           // VCO = 126 x 8 = 1008 MHz (inside 500-1250)
    defparam u_pll.PSDA_SEL = "0000";
    defparam u_pll.DYN_DA_EN = "true";
    defparam u_pll.DUTYDA_SEL = "1000";
    defparam u_pll.CLKOUT_FT_DIR = 1'b1;
    defparam u_pll.CLKOUTP_FT_DIR = 1'b1;
    defparam u_pll.CLKOUT_DLY_STEP = 0;
    defparam u_pll.CLKOUTP_DLY_STEP = 0;
    defparam u_pll.CLKFB_SEL = "internal";
    defparam u_pll.CLKOUT_BYPASS = "false";
    defparam u_pll.CLKOUTP_BYPASS = "false";
    defparam u_pll.CLKOUTD_BYPASS = "false";
    defparam u_pll.DYN_SDIV_SEL = 2;
    defparam u_pll.CLKOUTD_SRC = "CLKOUT";
    defparam u_pll.CLKOUTD3_SRC = "CLKOUT";
    defparam u_pll.DEVICE = "GW2A-18C";

    CLKDIV u_div (.HCLKIN(fclk), .RESETN(locked), .CALIB(gnd), .CLKOUT(pclk));
    defparam u_div.DIV_MODE = "5";
    defparam u_div.GSREN = "false";

    // serializers: three colour channels + the clock channel (5 ones, 5 zeros)
    wire [9:0] word [0:3];
    assign word[0] = tmds_b;
    assign word[1] = tmds_g;
    assign word[2] = tmds_r;
    assign word[3] = 10'b0000011111;
    wire [3:0] ser;

    genvar i;
    generate for (i = 0; i < 4; i = i + 1) begin : ch
        OSER10 u_ser (
            .Q(ser[i]),
            .D0(word[i][0]), .D1(word[i][1]), .D2(word[i][2]), .D3(word[i][3]), .D4(word[i][4]),
            .D5(word[i][5]), .D6(word[i][6]), .D7(word[i][7]), .D8(word[i][8]), .D9(word[i][9]),
            .PCLK(pclk), .FCLK(fclk), .RESET(~locked)
        );
        defparam u_ser.GSREN = "false";
        defparam u_ser.LSREN = "true";
    end endgenerate

    TLVDS_OBUF u_ob0 (.I(ser[0]), .O(tmds_d_p[0]), .OB(tmds_d_n[0]));
    TLVDS_OBUF u_ob1 (.I(ser[1]), .O(tmds_d_p[1]), .OB(tmds_d_n[1]));
    TLVDS_OBUF u_ob2 (.I(ser[2]), .O(tmds_d_p[2]), .OB(tmds_d_n[2]));
    TLVDS_OBUF u_obc (.I(ser[3]), .O(tmds_clk_p),  .OB(tmds_clk_n));
endmodule
