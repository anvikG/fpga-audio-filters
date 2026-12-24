// =============================================================
// debounce.v
// 2-flop synchroniser + "stable for 10 ms" filter for a switch.
// =============================================================
module debounce #(
    parameter CLK_HZ = 100_000_000,
    parameter MS     = 10
)(
    input  wire clk,
    input  wire raw,
    output reg  clean = 1'b0
);
    localparam N = CLK_HZ / 1000 * MS;
    reg s0 = 0, s1 = 0;
    reg [$clog2(N+1)-1:0] cnt = 0;
    always @(posedge clk) begin
        s0 <= raw; s1 <= s0;                       // synchronise
        if (s1 == clean) cnt <= 0;
        else if (cnt == N) begin clean <= s1; cnt <= 0; end
        else cnt <= cnt + 1'b1;
    end
endmodule
