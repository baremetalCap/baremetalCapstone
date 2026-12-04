// ============================================================================
//  loader.v - program loader (Section 6)
//  Puts a new program into RAM over the USB serial line, without rebuilding
//  the FPGA design. While it works, the CPU is held in reset.
//
//  Laptop                               Board
//  ------                               -----
//  0x87 (LOAD)                    ->    hold CPU, clear RAM + screen to 0 (1.2 ms)
//                                 <-    0x93 READY
//  addr_hi addr_lo cnt_hi cnt_lo  ->    first word address, number of words
//  cnt words, high byte first     ->    written to RAM[addr], RAM[addr+1], ...
//  sum_hi sum_lo                  ->    16-bit sum of all the words
//                                 <-    0x91 OK  or  0x92 ERROR (bad sum,
//                                       bad range, or a 0.6 s silence)
//  Then the CPU is released and starts at 0x0004 (paused if PAUSE was sent).
// ============================================================================
`timescale 1ns/1ps
module loader #(
    parameter TIMEOUT_BITS = 24          // 2^24 clocks = 0.62 s at 27 MHz
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        rx_valid,         // every byte from the laptop
    input  wire [7:0]  rx_data,
    output wire        busy,             // 1 = loading: CPU held in reset, loader owns the memories
    // memory write port
    output reg  [14:0] ram_addr,
    output reg  [15:0] ram_wdata,
    output reg         ram_we,
    output reg  [12:0] fb_addr,
    output reg         fb_we,            // framebuffer data is always 0 (clear)
    output reg         txt_we,           // text memory cleared too (same address as fb_addr)
    // reply byte to the laptop
    output wire        reply_valid,
    output wire [7:0]  reply_data,
    input  wire        reply_ack
);
    localparam L_IDLE = 3'd0, L_CLEAR = 3'd1, L_READY = 3'd2, L_HDR = 3'd3,
               L_DATA = 3'd4, L_SUM = 3'd5, L_REPLY = 3'd6;

    reg [2:0]  state;
    reg [14:0] ptr;                      // clear pointer
    reg [1:0]  hc;                       // header byte counter
    reg [7:0]  a_hi, a_lo, c_hi, hib;    // saved bytes
    reg [15:0] addr, cnt, sum;
    reg        half;                     // 0 = expecting the high byte of a word
    reg [7:0]  result;
    reg [TIMEOUT_BITS-1:0] tcnt;

    assign busy        = (state != L_IDLE);
    assign reply_valid = (state == L_READY) || (state == L_REPLY);
    assign reply_data  = (state == L_READY) ? 8'h93 : result;

    wire [15:0] new_cnt = {c_hi, rx_data};
    wire [16:0] end_adr = {1'b0, a_hi, a_lo} + {1'b0, new_cnt};
    wire        waiting = (state == L_HDR) || (state == L_DATA) || (state == L_SUM);

    always @(posedge clk) begin
        ram_we <= 1'b0;
        fb_we  <= 1'b0;
        txt_we <= 1'b0;
        if (rst) begin
            state <= L_IDLE;  ptr <= 15'd0;  hc <= 2'd0;  half <= 1'b0;
            addr <= 16'd0;  cnt <= 16'd0;  sum <= 16'd0;  result <= 8'h92;  tcnt <= 0;
            ram_addr <= 15'd0;  ram_wdata <= 16'd0;  fb_addr <= 13'd0;
        end else begin
            // silence timer: restarts on every byte while we wait for data
            if (!waiting || rx_valid) tcnt <= 0; else tcnt <= tcnt + 1'b1;

            case (state)
            L_IDLE:
                if (rx_valid && rx_data == 8'h87) begin state <= L_CLEAR; ptr <= 15'd0; end

            L_CLEAR: begin                               // one RAM word per clock
                ram_we <= 1'b1;  ram_addr <= ptr;  ram_wdata <= 16'd0;
                fb_we  <= (ptr < 15'd4800);  fb_addr <= ptr[12:0];
                txt_we <= (ptr < 15'd2048);
                ptr    <= ptr + 15'd1;
                if (ptr == 15'h7FFF) state <= L_READY;
            end

            L_READY:
                if (reply_ack) begin state <= L_HDR; hc <= 2'd0; half <= 1'b0; sum <= 16'd0; end

            L_HDR:
                if (tcnt[TIMEOUT_BITS-1]) begin result <= 8'h92; state <= L_REPLY; end
                else if (rx_valid) begin
                    hc <= hc + 2'd1;
                    case (hc)
                        2'd0: a_hi <= rx_data;
                        2'd1: a_lo <= rx_data;
                        2'd2: c_hi <= rx_data;
                        default: begin
                            addr <= {a_hi, a_lo};
                            cnt  <= new_cnt;
                            if (new_cnt == 16'd0 || end_adr > 17'h08000) begin
                                result <= 8'h92; state <= L_REPLY;     // would not fit in RAM
                            end else state <= L_DATA;
                        end
                    endcase
                end

            L_DATA:
                if (tcnt[TIMEOUT_BITS-1]) begin result <= 8'h92; state <= L_REPLY; end
                else if (rx_valid) begin
                    if (!half) begin hib <= rx_data; half <= 1'b1; end
                    else begin
                        ram_we <= 1'b1;  ram_addr <= addr[14:0];  ram_wdata <= {hib, rx_data};
                        sum  <= sum + {hib, rx_data};
                        addr <= addr + 16'd1;
                        cnt  <= cnt - 16'd1;
                        half <= 1'b0;
                        if (cnt == 16'd1) state <= L_SUM;
                    end
                end

            L_SUM:
                if (tcnt[TIMEOUT_BITS-1]) begin result <= 8'h92; state <= L_REPLY; end
                else if (rx_valid) begin
                    if (!half) begin hib <= rx_data; half <= 1'b1; end
                    else begin
                        result <= ({hib, rx_data} == sum) ? 8'h91 : 8'h92;
                        state  <= L_REPLY;
                    end
                end

            L_REPLY:
                if (reply_ack) state <= L_IDLE;

            default: state <= L_IDLE;
            endcase
        end
    end
endmodule
