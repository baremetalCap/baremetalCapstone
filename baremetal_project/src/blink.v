// blink.v - SAGA-16 Section 1 bring-up test (Tang Primer 20K Dock)
// LED0/LED5 alternate at 1 Hz, S0/S1 shown on LED1/LED2, LED3/LED4 = polarity test.
module top (
    input  wire       clk,     // 27 MHz crystal (pin H11)
    input  wire       btn_s0,  // button S0 (pin T10)
    input  wire       btn_s1,  // button S1 (pin T3)
    output wire [5:0] led      // LED0..LED5 as printed on the Dock
);

    localparam HALF_SECOND = 24'd13_499_999;   // 13.5 M ticks of 27 MHz = 0.5 s

    reg [23:0] count = 24'd0;
    reg        beat  = 1'b0;

    always @(posedge clk) begin
        if (count == HALF_SECOND) begin
            count <= 24'd0;
            beat  <= ~beat;
        end else begin
            count <= count + 24'd1;
        end
    end

    assign led[0] =  beat;    // blinks
    assign led[5] = ~beat;    // blinks opposite to LED0
    assign led[1] =  btn_s0;  // raw level of button S0
    assign led[2] =  btn_s1;  // raw level of button S1
    assign led[3] =  1'b0;    // always 0  -> polarity test
    assign led[4] =  1'b1;    // always 1  -> polarity test

endmodule
