// ============================================================================
//  tb_cpu.v - runs one program on the Verilog SAGA-16 and writes:
//     trace   : one line per instruction, same format as saga16 --trace
//     output  : everything the program printed
//     fbhex   : the 4800 framebuffer words at the end
//  Usage (see tools/test_cpu.sh):
//     vvp build/tb_cpu.vvp +HEX=prog.hex +TRACE=t.txt +OUT=o.txt +FB=fb.txt +MAX=200000
// ============================================================================
`timescale 1ns/1ps
module tb_cpu;
    reg clk = 0, rst = 1;
    always #5 clk = ~clk;

    wire out_valid; wire [7:0] out_data; wire in_ack;
    wire [5:0] leds; wire halted, fatal, retire; wire [15:0] retire_pc, retire_ir, vid_data;

    saga16_core #(.INIT_FILE(""), .VSYNC_SIM(1)) dut (
        .clk(clk), .rst(rst),
        .out_valid(out_valid), .out_data(out_data), .out_ready(1'b1),
        .in_valid(1'b1), .in_data(8'd0), .in_ack(in_ack),       // GETC reads 0, like end-of-input
        .leds(leds), .buttons(4'd0), .key_in(16'd0), .frame_tick(1'b0),
        .vid_clk(clk), .vid_addr(13'd0), .vid_data(vid_data),
        .halted(halted), .fatal(fatal),
        .retire(retire), .retire_pc(retire_pc), .retire_ir(retire_ir)
    );

    reg [8*512-1:0] hexfile, tracefile, outfile, fbfile;
    integer tf, of, ff, n, maxn, i;

    initial begin
        if (!$value$plusargs("HEX=%s",   hexfile))   begin $display("missing +HEX=");   $finish; end
        if (!$value$plusargs("TRACE=%s", tracefile)) tracefile = "build/trace_v.txt";
        if (!$value$plusargs("OUT=%s",   outfile))   outfile   = "build/out_v.txt";
        if (!$value$plusargs("FB=%s",    fbfile))    fbfile    = "build/fb_v.txt";
        if (!$value$plusargs("MAX=%d",   maxn))      maxn      = 10000000;
        #1 $readmemh(hexfile, dut.u_ram.mem);          // after the RAM's own zero-fill
        tf = $fopen(tracefile, "w");
        of = $fopen(outfile, "w");
        n  = 0;
        repeat (3) @(posedge clk);
        @(negedge clk) rst = 0;
    end

    // one trace line per finished instruction (same format as the C model)
    always @(negedge clk) begin
        if (!rst && retire) begin
            $fwrite(tf, "%h %h %h %h %h %h %h %h %h %h %h %h\n",
                retire_pc, retire_ir,
                dut.u_cpu.R[0], dut.u_cpu.R[1], dut.u_cpu.R[2], dut.u_cpu.R[3],
                dut.u_cpu.R[4], dut.u_cpu.R[5], dut.u_cpu.R[6], dut.u_cpu.R[7],
                dut.u_cpu.SP, dut.u_cpu.FLAGS);
            n = n + 1;
            if (halted || n >= maxn) finish_run;
        end
        if (!rst && out_valid) $fwrite(of, "%c", out_data);
    end

    task finish_run;
        begin
            $fclose(tf);
            $fclose(of);
            ff = $fopen(fbfile, "w");
            for (i = 0; i < 4800; i = i + 1) $fwrite(ff, "%h\n", dut.u_fb.mem[i]);
            $fclose(ff);
            $display("tb_cpu: %0d instructions, halted=%0d fatal=%0d, %0t ns", n, halted, fatal, $time);
            $finish;
        end
    endtask
endmodule
