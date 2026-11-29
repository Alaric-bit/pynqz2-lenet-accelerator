// pool_engine.v - 2x2 max pool, stride 2, C channels, H x W input (int8).
// 4 sequential reads per block (1-cycle BRAM latency), signed max.
module pool_engine #(
    parameter C = 6,
    parameter H = 28,
    parameter W = 28
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        start,
    output reg         done,
    output wire [31:0] x_ra,
    input  wire signed [7:0] x_rd,
    output reg         p_we,
    output reg  [31:0] p_wa,
    output reg  signed [7:0] p_wd
);
    localparam HO = H / 2, WO = W / 2;
    localparam NB = C * HO * WO;
    localparam S_IDLE = 0, S_A = 1, S_B = 2, S_C = 3, S_D = 4, S_E = 5, S_DONE = 6;
    reg [2:0] st;
    reg [31:0] blk;
    reg [3:0] ch, rr, cc;       // block position counters (replace division)
    reg signed [7:0] m;
    wire [31:0] base = ch * H * W + (2 * rr) * W + 2 * cc;
    wire [31:0] oidx = blk;
    wire signed [7:0] mx = (x_rd > m) ? x_rd : m;

    assign x_ra = (st == S_A) ? base :
                  (st == S_B) ? base + 1 :
                  (st == S_C) ? base + W : base + W + 1;

    always @(posedge clk) begin
        if (rst) begin
            st <= S_IDLE; done <= 0; blk <= 0; m <= 0;
            ch <= 0; rr <= 0; cc <= 0;
            p_we <= 0; p_wa <= 0; p_wd <= 0;
        end else begin
            p_we <= 0;
            case (st)
                S_IDLE: begin done <= 0; if (start) begin blk <= 0; ch <= 0; rr <= 0; cc <= 0; st <= S_A; end end
                S_A: st <= S_B;                 // base issued
                S_B: begin m <= x_rd; st <= S_C; end
                S_C: begin m <= mx; st <= S_D; end
                S_D: begin m <= mx; st <= S_E; end
                S_E: begin
                    m <= mx;
                    p_we <= 1; p_wa <= oidx; p_wd <= mx;
                    if (cc == WO - 1) begin
                        cc <= 0;
                        if (rr == HO - 1) begin rr <= 0; ch <= ch + 1; end
                        else rr <= rr + 1;
                    end else cc <= cc + 1;
                    if (blk == NB - 1) st <= S_DONE;
                    else begin blk <= blk + 1; st <= S_A; end
                end
                S_DONE: begin done <= 1; st <= S_IDLE; end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule
