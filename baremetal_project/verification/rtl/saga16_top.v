// ============================================================================
//  saga16_top.v - SAGA-16 on the Tang Primer 20K Dock (Section 4)
//  CPU + 64 KB RAM + screen memory, plus a UART on the USB-JTAG cable:
//    PUTC / PUTS / PRINT_INT  -> text to the laptop (pin M11)
//    GETC                     <- keys from the laptop (pin T13)
//  LEDs show the CPU's LED register (active-low on this board).
// ============================================================================
module top #(
    parameter INIT_FILE    = "C:/Users/lenovo/Desktop/capstone/baremetal_project/src/uart_demo.hex",
    parameter CLKS_PER_BIT = 234      // 27 MHz / 115200 baud
)(
    input  wire       clk,            // 27 MHz, pin H11
    input  wire       uart_rx,        // from the laptop, pin T13
    output wire       uart_tx,        // to the laptop,   pin M11
    output wire [5:0] led             // LED0..LED5
);
    // ---- power-on reset: hold the CPU in reset for the first 65536 clocks ----
    reg [16:0] por = 17'd0;
    wire rst = ~por[16];
    always @(posedge clk) if (!por[16]) por <= por + 17'd1;

    // ---- CPU console <-> UART ----
    wire       out_valid, out_ready, in_ack;
    wire [7:0] out_data;
    wire [7:0] rx_data;
    wire       rx_valid;
    reg  [7:0] rx_buf  = 8'd0;        // one received key, waiting for GETC
    reg        rx_have = 1'b0;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst(rst), .data(out_data), .valid(out_valid), .ready(out_ready), .tx(uart_tx)
    );
    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst(rst), .rx(uart_rx), .data(rx_data), .valid(rx_valid)
    );

    always @(posedge clk) begin
        if (rst)           rx_have <= 1'b0;
        else if (rx_valid) begin rx_buf <= rx_data; rx_have <= 1'b1; end
        else if (in_ack)   rx_have <= 1'b0;
    end

    // ---- the computer ----
    wire [5:0]  cpu_leds;
    wire        halted, fatal, retire;
    wire [15:0] retire_pc, retire_ir, vid_data;

    saga16_core #(.INIT_FILE(INIT_FILE), .VSYNC_SIM(0)) u_core (
        .clk(clk), .rst(rst),
        .out_valid(out_valid), .out_data(out_data), .out_ready(out_ready),
        .in_valid(rx_have), .in_data(rx_buf), .in_ack(in_ack),
        .leds(cpu_leds), .buttons(4'd0), .key_in(16'd0), .frame_tick(1'b0),
        .vid_clk(clk), .vid_addr(13'd0), .vid_data(vid_data),
        .halted(halted), .fatal(fatal),
        .retire(retire), .retire_pc(retire_pc), .retire_ir(retire_ir)
    );

    assign led = ~cpu_leds;           // LEDs are active-low on this board
endmodule
