// ============================================================================
//  tb_board.v - simulates the whole board: the laptop "types" keys into
//  uart_rx and decodes every byte the board sends on uart_tx.
//  A fast baud rate (CLKS_PER_BIT = 16) keeps the simulation short.
//  vvp build/tb_board.vvp +HEX=flat.hex +OUT=out.txt +KEYS=xHi
// ============================================================================
`timescale 1ns/1ps
module tb_board;
    parameter CPB = 16;
    reg clk = 0;  always #5 clk = ~clk;
    reg  rx = 1'b1;
    wire tx;
    wire [5:0] led;

    top #(.INIT_FILE(""), .CLKS_PER_BIT(CPB)) dut (.clk(clk), .uart_rx(rx), .uart_tx(tx), .led(led));

    reg [8*512-1:0] hexfile, outfile, keys;
    integer of, i, nk, k, d, nchars;
    reg [7:0] ch;

    // laptop -> board: send one byte as 8N1
    task send_byte(input [7:0] b);
        begin
            rx = 1'b0; repeat (CPB) @(posedge clk);                         // start bit
            for (i = 0; i < 8; i = i + 1) begin rx = b[i]; repeat (CPB) @(posedge clk); end
            rx = 1'b1; repeat (CPB) @(posedge clk);                         // stop bit
        end
    endtask

    // board -> laptop: decode every byte on tx
    initial begin
        nchars = 0;
        forever begin
            @(negedge tx);                                  // start bit begins
            repeat (CPB / 2) @(posedge clk);                // middle of start bit
            for (d = 0; d < 8; d = d + 1) begin repeat (CPB) @(posedge clk); ch[d] = tx; end
            repeat (CPB) @(posedge clk);                    // stop bit
            $fwrite(of, "%c", ch);
            nchars = nchars + 1;
        end
    end

    initial begin
        if (!$value$plusargs("HEX=%s", hexfile)) begin $display("missing +HEX="); $finish; end
        if (!$value$plusargs("OUT=%s", outfile)) outfile = "build/board_out.txt";
        if (!$value$plusargs("KEYS=%s", keys))   keys = "x";
        of = $fopen(outfile, "w");
        #1 $readmemh(hexfile, dut.u_core.u_ram.mem);
        // keys is right-aligned in the register: count its characters
        nk = 0; for (k = 0; k < 512; k = k + 1) if (keys[8*k +: 8] != 0) nk = k + 1;
        repeat (70000) @(posedge clk);                      // power-on reset (65536 clocks)
        repeat (40 * 10 * CPB * 100) @(posedge clk);         // let the banner print
        for (k = nk - 1; k >= 0; k = k - 1) begin
            send_byte(keys[8*k +: 8]);
            repeat (30 * 10 * CPB * 10) @(posedge clk);     // let the board answer
        end
        send_byte(8'd13);                                   // finally press Enter
        repeat (30 * 10 * CPB * 10) @(posedge clk);
        $fclose(of);
        $display("tb_board: %0d characters received, LEDs = %b (active-low)", nchars, led);
        $finish;
    end
endmodule
