// fc_engine.v - fully connected layer: y[o] = requant(sum_i x[i]*w[o*NIN+i] + b[o]).
// REQUANT=0 (fc3): store int32 acc directly as logits, no requant / no ReLU.
module fc_engine #(
    parameter NIN = 400,
    parameter NOUT = 120,
    parameter ACC_W = 32,
    parameter MQ_BITS = 44,
    parameter [MQ_BITS-1:0] M_Q = 0,
    parameter REQUANT = 1,
    parameter RELU = 1
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        start,
    output reg         done,
    output wire [31:0] x_ra,
    input  wire signed [7:0] x_rd,
    output wire [31:0] w_ra,
    input  wire signed [7:0] w_rd,
    output wire [31:0] b_ra,
    input  wire signed [31:0] b_rd,
    output reg         acc_we,
    output reg  [31:0] acc_wa,
    output reg  signed [31:0] acc_wd,
    output reg         y_we,
    output reg  [31:0] y_wa,
    output reg  signed [7:0] y_wd
);
    localparam S_IDLE = 0, S_BIAS = 1, S_LOAD = 2, S_MAC = 3,
               S_STORE = 4, S_R1 = 5, S_R2 = 6, S_DONE = 7, S_NEXT = 8,
               S_PIPE = 9, S_FLUSH = 10, S_R3 = 11;
    reg [3:0] st;
    reg [31:0] o, i;
    reg signed [ACC_W-1:0] acc;
    reg signed [15:0] mul_r;    // MAC pipeline register
    wire [31:0] isel = (st == S_LOAD) ? 0 : i + 1;
    assign x_ra = isel;
    assign w_ra = o * NIN + isel;
    assign b_ra = o;
    (* use_dsp = "no" *) wire signed [15:0] mul = x_rd * w_rd;
    wire rq_vin = (st == S_STORE) && (REQUANT != 0);
    wire rq_vout;
    wire signed [7:0] rq_y;
    requant_unit #(.ACC_W(ACC_W), .MQ_BITS(MQ_BITS), .M_Q(M_Q), .RELU(RELU)) u_rq (
        .clk(clk), .rst(rst), .vin(rq_vin), .acc(acc), .vout(rq_vout), .y(rq_y));

    always @(posedge clk) begin
        if (rst) begin
            st <= S_IDLE; done <= 0; o <= 0; i <= 0; acc <= 0; mul_r <= 0;
            acc_we <= 0; y_we <= 0; acc_wa <= 0; acc_wd <= 0; y_wa <= 0; y_wd <= 0;
        end else begin
            acc_we <= 0; y_we <= 0;
            case (st)
                S_IDLE: begin done <= 0; if (start) begin o <= 0; st <= S_BIAS; end end
                S_BIAS: st <= S_LOAD;
                S_LOAD: begin acc <= b_rd; i <= 0; st <= S_PIPE; end
                S_PIPE: begin
                    mul_r <= mul;              // capture product of i=0
                    i <= 1;
                    st <= S_MAC;
                end
                S_MAC: begin
                    acc <= acc + {{(ACC_W-16){mul_r[15]}}, mul_r};
                    mul_r <= mul;              // capture product of i
                    if (i == NIN - 1) st <= S_FLUSH;
                    else begin i <= i + 1; st <= S_MAC; end
                end
                S_FLUSH: begin
                    acc <= acc + {{(ACC_W-16){mul_r[15]}}, mul_r};
                    st <= S_STORE;
                end
                S_STORE: begin
                    acc_we <= 1; acc_wa <= o; acc_wd <= acc;
                    st <= (REQUANT != 0) ? S_R1 : S_NEXT;
                end
                S_R1: st <= S_R2;
                S_R2: st <= S_R3;
                S_R3: begin
                    y_we <= 1; y_wa <= o; y_wd <= rq_y;
                    st <= S_NEXT;
                end
                S_NEXT: begin
                    if (o == NOUT - 1) st <= S_DONE;
                    else begin o <= o + 1; st <= S_BIAS; end
                end
                S_DONE: begin done <= 1; st <= S_IDLE; end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule
