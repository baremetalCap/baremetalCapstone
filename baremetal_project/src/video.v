// ============================================================================
//  video.v - turns the SAGA-16 framebuffer into a 640 x 480, 60 Hz picture
//  (Section 7). Runs on the pixel clock (25.2 MHz).
//
//  One SAGA-16 pixel (160 x 120) becomes a 4 x 4 block on the monitor.
//  Framebuffer word for monitor pixel (h, v):  (v/4)*40 + h/16
//  Nibble inside the word: leftmost pixel = top nibble (spec v1.1).
//
//  Text layer (Section 10b): 80 x 25 characters of 8 x 16 pixels at full
//  resolution, monitor rows 40-439, drawn on top of the graphics. A letter's
//  dots use its letter colour; elsewhere its background colour, unless that
//  is 0 (see-through), in which case the graphics show.
//
//  Standard 640 x 480 @ 60 Hz timing (both sync pulses active-low):
//      horizontal: 640 visible + 16 front porch + 96 sync + 48 back porch = 800
//      vertical:   480 visible + 10 front porch +  2 sync + 33 back porch = 525
//  25.2 MHz / (800 x 525) = 60.0 frames per second.
// ============================================================================
`timescale 1ns/1ps
module video (
    input  wire        pclk,
    input  wire        rst,
    // framebuffer read port (1 clock read latency)
    output wire [12:0] fb_addr,
    input  wire [15:0] fb_data,
    // text memory read port (1 clock read latency)
    output wire [10:0] txt_addr,
    input  wire [15:0] txt_data,
    // picture out
    output reg  [7:0]  r, g, b,
    output reg         hs, vs, de,       // hs/vs active-low, de = 1 inside the picture
    output reg         frame_start       // 1 clock at the start of vertical blanking
);
    reg [9:0] h, v;

    // ---- stage 0: where are we on the screen? ----
    always @(posedge pclk) begin
        if (rst) begin h <= 10'd0; v <= 10'd0; end
        else if (h == 10'd799) begin
            h <= 10'd0;
            v <= (v == 10'd524) ? 10'd0 : v + 10'd1;
        end else h <= h + 10'd1;
    end

    wire [6:0] row  = v[8:2];                                  // SAGA-16 row 0..119
    assign fb_addr  = {row, 5'd0} + {2'd0, row, 3'd0} + {7'd0, h[9:4]};   // row*40 + h/16
    wire vis0 = (h < 10'd640) && (v < 10'd480);
    wire [9:0] vt   = v - 10'd40;                              // line inside the text area
    wire       txt0 = vis0 && (v >= 10'd40) && (v < 10'd440);
    wire [4:0] trow = vt[8:4];                                 // text row 0..24
    assign txt_addr = {trow, 6'd0} + {2'd0, trow, 4'd0} + {4'd0, h[9:3]};   // trow*80 + column
    wire hs0  = !((h >= 10'd656) && (h < 10'd752));
    wire vs0  = !((v >= 10'd490) && (v < 10'd492));

    // ---- stage 1: the framebuffer word arrives ----
    reg [1:0] nib1;  reg vis1, hs1, vs1, txt1;  reg [3:0] grow1;  reg [2:0] gx1;
    always @(posedge pclk) begin
        nib1 <= h[3:2];  vis1 <= vis0;  hs1 <= hs0;  vs1 <= vs0;
        txt1 <= txt0;  grow1 <= vt[3:0];  gx1 <= h[2:0];
    end
    wire [3:0] gfx = (nib1 == 2'd0) ? fb_data[15:12] :
                     (nib1 == 2'd1) ? fb_data[11:8]  :
                     (nib1 == 2'd2) ? fb_data[7:4]   : fb_data[3:0];
    // the character's dots for this pixel row
    wire [7:0] fbits;
    font8x16 u_font (.addr({txt_data[6:0], grow1}), .bits(fbits));
    wire dot = txt1 && !txt_data[7] && fbits[3'd7 - gx1];
    wire [3:0] colour = dot ? txt_data[11:8] :
                        (txt1 && txt_data[15:12] != 4'd0) ? txt_data[15:12] : gfx;

    // ---- stage 2: colour number -> red, green, blue (16-colour CGA palette) ----
    reg [23:0] rgb;
    always @(*) begin
        case (colour)
            4'h0: rgb = 24'h000000;  4'h1: rgb = 24'h0000AA;  4'h2: rgb = 24'h00AA00;  4'h3: rgb = 24'h00AAAA;
            4'h4: rgb = 24'hAA0000;  4'h5: rgb = 24'hAA00AA;  4'h6: rgb = 24'hAA5500;  4'h7: rgb = 24'hAAAAAA;
            4'h8: rgb = 24'h555555;  4'h9: rgb = 24'h5555FF;  4'hA: rgb = 24'h55FF55;  4'hB: rgb = 24'h55FFFF;
            4'hC: rgb = 24'hFF5555;  4'hD: rgb = 24'hFF55FF;  4'hE: rgb = 24'hFFFF55;  default: rgb = 24'hFFFFFF;
        endcase
    end
    always @(posedge pclk) begin
        if (rst) begin
            r <= 8'd0; g <= 8'd0; b <= 8'd0; hs <= 1'b1; vs <= 1'b1; de <= 1'b0; frame_start <= 1'b0;
        end else begin
            {r, g, b} <= vis1 ? rgb : 24'd0;
            hs <= hs1;  vs <= vs1;  de <= vis1;
            frame_start <= (h == 10'd0) && (v == 10'd480);
        end
    end
endmodule
