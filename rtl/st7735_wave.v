// =============================================================
// st7735_wave.v
// Draws the live audio waveform on a 160x128 ST7735 SPI TFT.
//
// No frame buffer (it would need 40 KB of BRAM). Instead:
//   1. capture a snapshot of 160 samples (7-bit y values)
//   2. draw the screen one column at a time:
//        CASET x..x, RASET 0..127, RAMWR, then 128 pixels
//      each pixel is computed on the fly (trace / grid / background)
//   3. re-arm the capture and repeat (~30 frames per second)
//
// SPI: mode 0, write-only, SCK = clk / SPI_DIV (12.5 MHz @ 100 MHz).
// =============================================================
module st7735_wave #(
    parameter CLK_HZ  = 100_000_000,
    parameter SPI_DIV = 8,
    parameter DECIM   = 2,      // keep every 2nd sample: 160 cols = 40 ms
    parameter X_OFF   = 0,      // some ST7735 modules need a 1-2 px offset
    parameter Y_OFF   = 0,
    parameter MS_TICKS = CLK_HZ / 1000   // shrink for simulation
)(
    input  wire               clk,
    input  wire               rst,
    input  wire               sample_valid,
    input  wire signed [15:0] sample,
    input  wire [1:0]         mode,        // selects trace colour
    output wire               tft_sck,
    output wire               tft_mosi,
    output wire               tft_dc,
    output wire               tft_cs,
    output reg                tft_rst_n
);
    // ---------------- colours (RGB565) ----------------
    localparam [15:0] C_BG    = 16'h10C5;  // navy  #101B2E
    localparam [15:0] C_GRID  = 16'h3A0D;  // dim grid
    localparam [15:0] C_AXIS  = 16'h5AF1;  // centre line
    reg [15:0] c_trace;
    always @(*) case (mode)
        2'b00: c_trace = 16'hFFFF;   // bypass   : white
        2'b01: c_trace = 16'h7D9F;   // low-pass : blue
        2'b10: c_trace = 16'hFCC7;   // high-pass: orange
        2'b11: c_trace = 16'h4ECC;   // band-pass: green
    endcase

    // ---------------- SPI byte transmitter ----------------
    reg       tx_start;
    reg [7:0] tx_byte;
    reg       tx_dc;
    wire      tx_busy;
    spi_byte_tx #(.DIV(SPI_DIV)) u_spi (
        .clk(clk), .rst(rst), .start(tx_start), .din(tx_byte), .dc_in(tx_dc),
        .busy(tx_busy), .sck(tft_sck), .mosi(tft_mosi), .dc(tft_dc));
    assign tft_cs = 1'b0;            // only device on the bus: keep selected

    // ---------------- init sequence ROM ----------------
    // {type[1:0], value[7:0]}  type: 0 = command, 1 = data,
    //                                2 = delay (value x 10 ms), 3 = end
    reg [9:0] init_rom [0:15];
    initial begin
        init_rom[0]  = {2'd0, 8'h01};  // SWRESET
        init_rom[1]  = {2'd2, 8'd15};  //   150 ms
        init_rom[2]  = {2'd0, 8'h11};  // SLPOUT
        init_rom[3]  = {2'd2, 8'd15};  //   150 ms
        init_rom[4]  = {2'd0, 8'h3A};  // COLMOD
        init_rom[5]  = {2'd1, 8'h05};  //   16-bit RGB565
        init_rom[6]  = {2'd0, 8'h36};  // MADCTL
        init_rom[7]  = {2'd1, 8'h60};  //   landscape (MX|MV); try 8'h68 if R/B swapped
        init_rom[8]  = {2'd0, 8'h20};  // INVOFF
        init_rom[9]  = {2'd0, 8'h13};  // NORON
        init_rom[10] = {2'd2, 8'd1};   //   10 ms
        init_rom[11] = {2'd0, 8'h29};  // DISPON
        init_rom[12] = {2'd2, 8'd10};  //   100 ms
        init_rom[13] = {2'd3, 8'h00};  // end
        init_rom[14] = 0; init_rom[15] = 0;
    end

    // ---------------- snapshot buffer ----------------
    reg [6:0] wave [0:159];
    reg [7:0] cap_idx;
    reg [1:0] decim_cnt;
    reg       capturing;
    wire [6:0] y_new = 7'd63 - sample[15:9];        // +full scale -> top row

    // ---------------- main FSM ----------------
    localparam S_RST_LO = 0, S_RST_HI = 1, S_INIT = 2, S_DELAY = 3,
               S_WAIT   = 4, S_HDR    = 5, S_PIX  = 6, S_NEXT  = 7;
    reg [2:0]  state;
    reg [31:0] dly;
    reg [3:0]  ip;            // init pointer
    reg [7:0]  col;           // 0..159
    reg [3:0]  hb;            // header byte index 0..10
    reg [7:0]  row;           // 0..127
    reg        lo_byte;       // 0: send pixel high byte, 1: low byte

    // pixel colour for (col, row)
    wire [6:0] y_cur  = wave[col];
    wire [6:0] y_prev = (col == 0) ? wave[0] : wave[col-1];
    wire [6:0] y_lo   = (y_cur < y_prev) ? y_cur : y_prev;
    wire [6:0] y_hi   = (y_cur < y_prev) ? y_prev : y_cur;
    reg  [15:0] pix;
    always @(*) begin
        if (row[6:0] >= y_lo && row[6:0] <= y_hi)        pix = c_trace;
        else if (row == 64)                              pix = C_AXIS;
        else if ((col % 20 == 0) && row[1:0] == 2'b00)   pix = C_GRID;  // dotted
        else if ((row % 32 == 0) && col[1:0] == 2'b00)   pix = C_GRID;
        else                                             pix = C_BG;
    end

    // column header: CASET x x, RASET 0 127, RAMWR
    reg [8:0] hdr;            // {dc, byte}
    always @(*) case (hb)
        4'd0:  hdr = {1'b0, 8'h2A};
        4'd1:  hdr = {1'b1, 8'h00};
        4'd2:  hdr = {1'b1, col + X_OFF[7:0]};
        4'd3:  hdr = {1'b1, 8'h00};
        4'd4:  hdr = {1'b1, col + X_OFF[7:0]};
        4'd5:  hdr = {1'b0, 8'h2B};
        4'd6:  hdr = {1'b1, 8'h00};
        4'd7:  hdr = {1'b1, Y_OFF[7:0]};
        4'd8:  hdr = {1'b1, 8'h00};
        4'd9:  hdr = {1'b1, 8'd127 + Y_OFF[7:0]};
        default: hdr = {1'b0, 8'h2C};
    endcase

    wire can_send = !tx_busy && !tx_start;

    always @(posedge clk) begin
        if (rst) begin
            state <= S_RST_LO; tft_rst_n <= 0; dly <= 0; ip <= 0;
            tx_start <= 0; tx_byte <= 0; tx_dc <= 0;
            col <= 0; hb <= 0; row <= 0; lo_byte <= 0;
            cap_idx <= 0; decim_cnt <= 0; capturing <= 1;
        end else begin
            tx_start <= 0;

            // ---------- capture (independent of drawing) ----------
            if (capturing && sample_valid) begin
                if (decim_cnt == DECIM-1) begin
                    decim_cnt <= 0;
                    wave[cap_idx] <= y_new;
                    if (cap_idx == 159) begin cap_idx <= 0; capturing <= 0; end
                    else cap_idx <= cap_idx + 1'b1;
                end else decim_cnt <= decim_cnt + 1'b1;
            end

            case (state)
            S_RST_LO: begin                                   // 10 ms low
                tft_rst_n <= 0;
                if (dly == 10*MS_TICKS) begin dly <= 0; state <= S_RST_HI; end
                else dly <= dly + 1;
            end
            S_RST_HI: begin                                   // 120 ms high
                tft_rst_n <= 1;
                if (dly == 120*MS_TICKS) begin dly <= 0; state <= S_INIT; end
                else dly <= dly + 1;
            end
            S_INIT: if (can_send) begin
                case (init_rom[ip][9:8])
                    2'd0, 2'd1: begin
                        tx_byte <= init_rom[ip][7:0];
                        tx_dc   <= init_rom[ip][8];           // 1 = data
                        tx_start <= 1;
                        ip <= ip + 1'b1;
                    end
                    2'd2: begin dly <= init_rom[ip][7:0] * 10 * MS_TICKS; state <= S_DELAY; end
                    2'd3: state <= S_WAIT;
                endcase
            end
            S_DELAY: begin
                if (dly == 0) begin ip <= ip + 1'b1; state <= S_INIT; end
                else dly <= dly - 1;
            end
            S_WAIT: if (!capturing) begin                     // snapshot ready
                col <= 0; hb <= 0; state <= S_HDR;
            end
            S_HDR: if (can_send) begin
                tx_byte <= hdr[7:0]; tx_dc <= hdr[8]; tx_start <= 1;
                if (hb == 10) begin hb <= 0; row <= 0; lo_byte <= 0; state <= S_PIX; end
                else hb <= hb + 1'b1;
            end
            S_PIX: if (can_send) begin
                tx_byte  <= lo_byte ? pix[7:0] : pix[15:8];
                tx_dc    <= 1; tx_start <= 1;
                lo_byte  <= ~lo_byte;
                if (lo_byte) begin
                    if (row == 127) state <= S_NEXT;
                    else row <= row + 1'b1;
                end
            end
            S_NEXT: begin
                if (col == 159) begin
                    capturing <= 1;                           // re-arm snapshot
                    state <= S_WAIT;
                end else begin
                    col <= col + 1'b1; hb <= 0; state <= S_HDR;
                end
            end
            endcase
        end
    end
endmodule

// -------------------------------------------------------------
// spi_byte_tx: SPI mode 0, MSB first, write-only.
// DC is latched with the byte so it is stable for all 8 bits.
// -------------------------------------------------------------
module spi_byte_tx #(
    parameter DIV = 8                 // SCK = clk / DIV (DIV even)
)(
    input  wire       clk,
    input  wire       rst,
    input  wire       start,
    input  wire [7:0] din,
    input  wire       dc_in,
    output reg        busy,
    output reg        sck,
    output wire       mosi,
    output reg        dc
);
    reg [7:0] sr;
    reg [2:0] bitn;
    reg [$clog2(DIV)-1:0] ph;
    assign mosi = sr[7];
    always @(posedge clk) begin
        if (rst) begin busy <= 0; sck <= 0; sr <= 0; bitn <= 0; ph <= 0; dc <= 0; end
        else if (!busy) begin
            sck <= 0;
            if (start) begin sr <= din; dc <= dc_in; busy <= 1; bitn <= 0; ph <= 0; end
        end else begin
            ph <= ph + 1'b1;
            if (ph == DIV/2 - 1) sck <= 1;                   // rising edge: TFT samples
            if (ph == DIV - 1) begin                         // falling edge: next bit
                sck <= 0;
                ph  <= 0;
                sr  <= {sr[6:0], 1'b0};
                if (bitn == 7) busy <= 0;
                bitn <= bitn + 1'b1;
            end
        end
    end
endmodule
