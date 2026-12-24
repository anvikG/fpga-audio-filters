// tb_fir.v - feeds mem/audio.mem (demo tones: 300 Hz + 2.5 kHz) through
// both FIRs, writes tb/fir_out.txt;  scripts/check_fir.py measures each tone.
`timescale 1ns/1ps
module tb_fir;
    reg clk = 0, rst = 1; always #5 clk = ~clk;
    reg [7:0] rom [0:32767]; initial $readmemh("mem/audio.mem", rom);
    reg v = 0; reg signed [15:0] x = 0;
    wire vl, vh; wire signed [15:0] yl, yh;
    fir_serial #(.COEF_FILE("mem/fir_lp.mem")) lp(.clk(clk), .rst(rst), .in_valid(v), .in_sample(x), .out_valid(vl), .out_sample(yl));
    fir_serial #(.COEF_FILE("mem/fir_hp.mem")) hp(.clk(clk), .rst(rst), .in_valid(v), .in_sample(x), .out_valid(vh), .out_sample(yh));
    integer n, f;
    initial begin
        f = $fopen("tb/fir_out.txt", "w");
        repeat (3) @(posedge clk); rst <= 0;
        for (n = 0; n < 800; n = n + 1) begin
            @(posedge clk); x <= {rom[n] ^ 8'h80, 8'h00}; v <= 1;
            @(posedge clk); v <= 0;
            wait (vl && vh); @(posedge clk);
            $fdisplay(f, "%0d %0d %0d", x, yl, yh);
            repeat (5) @(posedge clk);
        end
        $fclose(f); $finish;
    end
endmodule
