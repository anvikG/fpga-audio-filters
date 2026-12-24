// tb_audio_top.v - system test (SIM_FAST, sample rate sped up)
//  * decodes the SPI bus like the ST7735 would and checks the init
//    sequence and the per-column CASET/RASET/RAMWR headers
//  * counts pixels of trace colour per frame for each switch mode
//  note: each frame shows the snapshot taken during the previous frame,
//        so the trace lags a switch change by one frame (~30 ms)
`timescale 1ns/1ps
module tb_audio_top;
    reg clk = 0, rst = 1; always #5 clk = ~clk;
    // Start away from mode 00 so the switch change triggers the always @(*) colour
    // case in st7735_wave.v, which otherwise stays X at time 0 in simulation.
    reg [1:0] sw = 2'b01;
    wire audio, l0, l1, sck, mosi, dc, cs, trst;
    audio_top #(.MEM_DIR("mem/"), .SIM_FAST(1)) dut(.clk100(clk), .rst_btn(rst), .sw(sw),
        .audio_out(audio), .led_lp(l0), .led_hp(l1),
        .tft_sck(sck), .tft_mosi(mosi), .tft_dc(dc), .tft_cs(cs), .tft_rst_n(trst));
    defparam dut.u_src.FS_HZ = 1_000_000;          // 100 clocks per sample in sim

    // ---------- SPI decoder (mode 0: sample on rising SCK) ----------
    reg [7:0] sr = 0; integer nb = 0, bytes = 0, cmds = 0, ramwr = 0, frames_px = 0;
    reg [7:0] log [0:63]; reg logdc [0:63];
    reg [15:0] px; reg hi = 0; integer trace_px = 0;
    always @(posedge sck) begin
        sr = {sr[6:0], mosi}; nb = nb + 1;
        if (nb == 8) begin
            nb = 0;
            if (bytes < 64) begin log[bytes] = sr; logdc[bytes] = dc; end
            bytes = bytes + 1;
            if (!dc) begin cmds = cmds + 1; if (sr == 8'h2C) ramwr = ramwr + 1; hi = 0; end
            else if (ramwr > 0) begin
                if (!hi) px[15:8] = sr; else begin px[7:0] = sr; if (px == dut.u_tft.c_trace) trace_px = trace_px + 1; end
                hi = ~hi;
            end
        end
    end


    integer errors = 0, i;
    reg [7:0] exp_init [0:10];
    initial begin
        exp_init[0]=8'h01; exp_init[1]=8'h11; exp_init[2]=8'h3A; exp_init[3]=8'h05; exp_init[4]=8'h36;
        exp_init[5]=8'h60; exp_init[6]=8'h20; exp_init[7]=8'h13; exp_init[8]=8'h29; exp_init[9]=8'h2A; exp_init[10]=8'h00;
        repeat (10) @(posedge clk); rst <= 0;
        wait (ramwr == 2);
        for (i = 0; i < 11; i = i + 1)
            if (log[i] !== exp_init[i]) begin $display("ERROR byte %0d = %h expected %h", i, log[i], exp_init[i]); errors = errors + 1; end
        $display("init + first header bytes OK (%0d checked)", 11);
        // one full frame per mode
        for (i = 0; i < 4; i = i + 1) begin
            sw = i; trace_px = 0;
            wait (ramwr % 160 == 1); wait (ramwr % 160 == 0); wait (ramwr % 160 == 1);
            $display("mode %b: %0d trace pixels in one frame (RAMWR count %0d)", sw, trace_px, ramwr);
            if (trace_px < 160) begin $display("ERROR: trace missing"); errors = errors + 1; end
        end
        if (cs !== 1'b0) errors = errors + 1;
        if (errors == 0) $display("PASS"); else $display("FAIL %0d", errors);
        $finish;
    end
    initial begin #400_000_000; $display("TIMEOUT"); $finish; end
endmodule
