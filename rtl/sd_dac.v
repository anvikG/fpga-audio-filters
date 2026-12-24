// =============================================================
// sd_dac.v
// First-order sigma-delta DAC for the board's audio jack.
// Runs at the full 100 MHz clock: the output bit's average
// equals the input level. The jack's RC low-pass filter turns
// the bit stream back into an analog voltage.
// =============================================================
module sd_dac (
    input  wire               clk,
    input  wire               rst,
    input  wire signed [15:0] din,      // signed audio sample
    output reg                dout      // 1-bit stream -> audio pin
);
    wire [15:0] level = din ^ 16'h8000; // signed -> unsigned (offset binary)
    reg  [16:0] acc;                    // 1 extra bit = carry
    always @(posedge clk) begin
        if (rst) begin acc <= 0; dout <= 0; end
        else begin
            acc  <= acc[15:0] + level;  // add, keep the remainder
            dout <= acc[16];            // carry out = output bit
        end
    end
endmodule
