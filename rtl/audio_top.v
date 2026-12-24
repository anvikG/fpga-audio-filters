// =============================================================
// audio_top.v  -  real-time audio filtering, top level
//
//  audio ROM (8 kHz) --+--> low-pass FIR  --+
//                      +--> high-pass FIR --+--> mode mux
//                      +--> band-pass FIR --+      |
//                                                               +--> sigma-delta DAC --> audio jack
//                                                               +--> ST7735 waveform
//  sw[1:0]: 00 bypass   01 low-pass   10 high-pass   11 band-pass (500-1500 Hz)
// =============================================================
module audio_top #(
    parameter AUDIO_LEN = 32768,
    parameter MEM_DIR   = "",            // e.g. "mem/" for simulation
    parameter SIM_FAST  = 0              // 1: shorter TFT delays in simulation
)(
    input  wire       clk100,
    input  wire       rst_btn,           // active high push button
    input  wire [1:0] sw,
    output wire       audio_out,         // to the audio jack RC filter
    output wire       led_lp, led_hp,    // show the active mode
    output wire       tft_sck, tft_mosi, tft_dc, tft_cs, tft_rst_n
);
    // ---------- reset synchroniser ----------
    reg [1:0] rs = 2'b11;
    always @(posedge clk100) rs <= {rs[0], rst_btn};
    wire rst = rs[1];

    // ---------- switches ----------
    wire sw_lp, sw_hp;
    debounce #(.MS(SIM_FAST ? 0 : 10)) db0 (.clk(clk100), .raw(sw[0]), .clean(sw_lp));
    debounce #(.MS(SIM_FAST ? 0 : 10)) db1 (.clk(clk100), .raw(sw[1]), .clean(sw_hp));
    wire [1:0] mode = {sw_hp, sw_lp};
    assign led_lp = sw_lp;
    assign led_hp = sw_hp;

    // ---------- source ----------
    wire               tick;
    wire signed [15:0] x;
    audio_player #(.AUDIO_LEN(AUDIO_LEN), .MEM_FILE({MEM_DIR, "audio.mem"})) u_src (
        .clk(clk100), .rst(rst), .sample_tick(tick), .sample(x));

    // the sample register updates on the tick; filters start one cycle later
    reg x_valid;
    always @(posedge clk100) x_valid <= tick;

    // ---------- filters (one DSP48 each) ----------
    wire signed [15:0] y_lp, y_hp, y_bp;
    wire v_lp, v_hp, v_bp;
    fir_serial #(.COEF_FILE({MEM_DIR, "fir_lp.mem"})) u_lp (
        .clk(clk100), .rst(rst), .in_valid(x_valid), .in_sample(x),
        .out_valid(v_lp), .out_sample(y_lp));
    fir_serial #(.COEF_FILE({MEM_DIR, "fir_hp.mem"})) u_hp (
        .clk(clk100), .rst(rst), .in_valid(x_valid), .in_sample(x),
        .out_valid(v_hp), .out_sample(y_hp));
    fir_serial #(.COEF_FILE({MEM_DIR, "fir_bp.mem"})) u_bp (
        .clk(clk100), .rst(rst), .in_valid(x_valid), .in_sample(x),
        .out_valid(v_bp), .out_sample(y_bp));

    // ---------- mode mux (update once per sample, after all filters) ----------
    reg signed [15:0] y;
    reg               y_valid;
    always @(posedge clk100) begin
        y_valid <= 1'b0;
        if (rst) y <= 0;
        else if (v_bp) begin                       // all three finish together
            case (mode)
                2'b00: y <= x;
                2'b01: y <= y_lp;
                2'b10: y <= y_hp;
                2'b11: y <= y_bp;
            endcase
            y_valid <= 1'b1;
        end
    end

    // ---------- outputs ----------
    sd_dac u_dac (.clk(clk100), .rst(rst), .din(y), .dout(audio_out));

    st7735_wave #(.MS_TICKS(SIM_FAST ? 10 : 100_000)) u_tft (
        .clk(clk100), .rst(rst), .sample_valid(y_valid), .sample(y), .mode(mode),
        .tft_sck(tft_sck), .tft_mosi(tft_mosi), .tft_dc(tft_dc), .tft_cs(tft_cs),
        .tft_rst_n(tft_rst_n));
endmodule
