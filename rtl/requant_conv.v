// requant_conv.v - identical logic to requant_unit.v, separate module name.
// XSim 2022.2 xelab crashes (EXCEPTION_ACCESS_VIOLATION in VlogCompiler::transform)
// when one child module is instantiated from two different parent modules
// (conv_engine + fc_engine both using requant_unit). Giving conv its own copy
// works around the tool bug; synthesis result is unchanged.
// y = clip(floor(acc * M + 0.5)), M = M_Q / 2^MQ_BITS, round-half-up.
// 3-cycle pipeline: p1 = product registered, s1 = product+half, y = shift+clamp.
module requant_conv #(
    parameter ACC_W   = 32,
    parameter MQ_BITS = 44,
    parameter [MQ_BITS-1:0] M_Q = 0,
    parameter RELU    = 1
)(
    input  wire                  clk,
    input  wire                  rst,
    input  wire                  vin,
    input  wire signed [ACC_W-1:0] acc,
    output reg                   vout,
    output reg  signed [7:0]     y
);
    wire signed [ACC_W+MQ_BITS-1:0] prod = acc * $signed({1'b0, M_Q});
    localparam signed [ACC_W+MQ_BITS:0] HALF = 1;
    reg  signed [ACC_W+MQ_BITS-1:0] p1;
    reg                             v0;
    wire signed [ACC_W+MQ_BITS:0]   sum  = p1 + (HALF <<< (MQ_BITS-1));
    reg  signed [ACC_W+MQ_BITS:0]   s1;
    reg                             v1;
    wire signed [ACC_W:0]           sh   = s1 >>> MQ_BITS;
    wire signed [ACC_W:0]           lo   = (RELU != 0) ? 0 : -127;
    wire signed [ACC_W:0]           cl   = (sh < lo) ? lo : ((sh > 127) ? 127 : sh);
    always @(posedge clk) begin
        if (rst) begin
            p1 <= 0; v0 <= 0; s1 <= 0; v1 <= 0; vout <= 0; y <= 0;
        end else begin
            p1 <= prod;
            v0 <= vin;
            s1 <= sum;
            v1 <= v0;
            vout <= v1;
            y <= cl[7:0];
        end
    end
endmodule
