// =============================================================
// fir_serial.v
// Time-multiplexed FIR filter: ONE multiplier (one DSP48),
// one multiply-accumulate per clock.
//
//   y[n] = sum_{i=0}^{TAPS-1} h[i] * x[n-i]
//
// At 100 MHz and fs = 8 kHz there are 12 500 clocks per sample;
// 31 taps need only 31 of them.
// Samples live in a circular buffer (LUT RAM), coefficients in a
// small ROM loaded from gen_fir.py output (Q1.15).
// =============================================================
module fir_serial #(
    parameter TAPS      = 31,
    parameter COEF_FILE = "fir_lp.mem"
)(
    input  wire               clk,
    input  wire               rst,
    input  wire               in_valid,
    input  wire signed [15:0] in_sample,
    output reg                out_valid,
    output reg  signed [15:0] out_sample
);
    localparam AW = $clog2(TAPS);

    reg signed [15:0] coef [0:TAPS-1];
    initial $readmemh(COEF_FILE, coef);

    reg signed [15:0] xbuf [0:TAPS-1];   // circular delay line
    integer k;
    initial for (k = 0; k < TAPS; k = k + 1) xbuf[k] = 0;   // power-up = silence
    reg [AW-1:0] wr_ptr;                 // where x[n] was written
    reg [AW-1:0] rd_ptr;                 // x[n-i]
    reg [AW-1:0] tap;                    // i
    reg          running;

    reg  signed [39:0] acc;
    wire signed [31:0] prod = xbuf[rd_ptr] * coef[tap];

    wire signed [39:0] acc_next = acc + prod;

    always @(posedge clk) begin
        if (rst) begin
            wr_ptr <= 0; rd_ptr <= 0; tap <= 0; running <= 0;
            acc <= 0; out_valid <= 0; out_sample <= 0;
        end else begin
            out_valid <= 0;
            if (in_valid && !running) begin
                // write x[n], then walk backwards through the history
                xbuf[wr_ptr] <= in_sample;
                rd_ptr  <= wr_ptr;
                wr_ptr  <= (wr_ptr == TAPS-1) ? 0 : wr_ptr + 1'b1;
                tap     <= 0;
                acc     <= 0;
                running <= 1;
            end else if (running) begin
                acc    <= acc_next;                       // MAC
                rd_ptr <= (rd_ptr == 0) ? TAPS-1 : rd_ptr - 1'b1;
                if (tap == TAPS-1) begin                  // last tap
                    running    <= 0;
                    out_valid  <= 1;
                    out_sample <= sat16(acc_next >>> 15); // Q1.15 result
                end else
                    tap <= tap + 1'b1;
            end
        end
    end

    function signed [15:0] sat16(input signed [39:0] v);
        begin
            if (v > 32767)       sat16 = 16'sh7FFF;
            else if (v < -32768) sat16 = 16'sh8000;
            else                 sat16 = v[15:0];
        end
    endfunction
endmodule
