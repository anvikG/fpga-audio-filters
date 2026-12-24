// =============================================================
// audio_player.v
// 8 kHz sample timer + BRAM audio ROM that loops forever.
// ROM holds 8-bit unsigned samples (from wav2mem.py); output is
// converted to 16-bit signed for the filter chain.
// =============================================================
module audio_player #(
    parameter CLK_HZ    = 100_000_000,
    parameter FS_HZ     = 8_000,
    parameter AUDIO_LEN = 32768,
    parameter MEM_FILE  = "audio.mem"
)(
    input  wire               clk,
    input  wire               rst,
    output reg                sample_tick,     // 1 pulse per sample
    output reg  signed [15:0] sample           // valid 1 cycle after tick
);
    localparam DIV = CLK_HZ / FS_HZ;           // 12500
    localparam AW  = $clog2(AUDIO_LEN);

    // ---------- sample-rate timer ----------
    reg [$clog2(DIV)-1:0] div_cnt;
    always @(posedge clk) begin
        if (rst) begin div_cnt <= 0; sample_tick <= 0; end
        else begin
            sample_tick <= (div_cnt == DIV-1);
            div_cnt     <= (div_cnt == DIV-1) ? 0 : div_cnt + 1'b1;
        end
    end

    // ---------- audio ROM (infers block RAM) ----------
    (* rom_style = "block" *)
    reg [7:0] rom [0:AUDIO_LEN-1];
    initial $readmemh(MEM_FILE, rom);

    reg [AW-1:0] addr;
    reg [7:0]    rom_q;
    always @(posedge clk) rom_q <= rom[addr];          // synchronous read

    always @(posedge clk) begin
        if (rst) begin addr <= 0; sample <= 0; end
        else if (sample_tick) begin
            sample <= {rom_q ^ 8'h80, 8'h00};          // unsigned -> signed, x256
            addr   <= (addr == AUDIO_LEN-1) ? 0 : addr + 1'b1;
        end
    end
endmodule
