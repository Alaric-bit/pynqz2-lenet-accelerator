// conv_engine.v - valid Conv2D, K x K, IC input / OC output channels.
// One 8x8 signed multiplier time-multiplexed over all MACs.
// Per output point: bias -> IC*K*K MACs -> store int32 acc -> requant+ReLU -> int8 y.
// BRAM read latency 1 cycle: addresses issued one state before data used.
module conv_engine #(
    parameter K = 5,
    parameter IC = 1,
    parameter OC = 6,
    parameter IW = 32,
    parameter IH = 32,
    parameter ACC_W = 32,
    parameter MQ_BITS = 44,
    parameter [MQ_BITS-1:0] M_Q = 0
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        start,
    output reg         done,
    // feature map read (port B of source bram)
    output wire [31:0] f_ra,
    input  wire signed [7:0] f_rd,
    // weight read
    output wire [31:0] w_ra,
    input  wire signed [7:0] w_rd,
    // bias read
    output wire [31:0] b_ra,
    input  wire signed [31:0] b_rd,
    // int32 acc write
    output reg         acc_we,
    output reg  [31:0] acc_wa,
    output reg  signed [31:0] acc_wd,
    // int8 y write
    output reg         y_we,
    output reg  [31:0] y_wa,
    output reg  signed [7:0] y_wd
);
    localparam NK = IC * K * K;
    localparam WO = IW - K + 1;
    localparam HO = IH - K + 1;
    localparam NW = WO * HO;

    localparam S_IDLE  = 0, S_BIAS = 1, S_LOAD = 2, S_MAC = 3,
               S_STORE = 4, S_R1 = 5, S_R2 = 6, S_DONE = 7,
               S_PIPE = 8, S_FLUSH = 9, S_R3 = 10;
    reg [3:0] st;
    reg [31:0] och, win, k;
    reg [2:0] ich, kr, kc;      // MAC counters (replace constant division)
    reg [4:0] r, c;             // window position counters
    reg signed [ACC_W-1:0] acc;
    reg signed [15:0] mul_r;    // MAC pipeline register (breaks BRAM->mul->acc chain)

    wire [31:0] oidx = och * NW + win;
    wire [31:0] ksel = (st == S_LOAD) ? 0 : k + 1;
    // next-counter values: address issued one state ahead of data use
    wire [2:0] ich_a = (st == S_LOAD) ? 3'd0 :
                       ((kc == K - 1 && kr == K - 1) ? ich + 1 : ich);
    wire [2:0] kr_a  = (st == S_LOAD) ? 3'd0 :
                       ((kc == K - 1) ? ((kr == K - 1) ? 3'd0 : kr + 1) : kr);
    wire [2:0] kc_a  = (st == S_LOAD) ? 3'd0 :
                       ((kc == K - 1) ? 3'd0 : kc + 1);

    assign f_ra = ich_a * IW * IH + (r + kr_a) * IW + (c + kc_a);
    assign w_ra = och * NK + ksel;
    assign b_ra = och;

    (* use_dsp = "no" *) wire signed [15:0] mul = f_rd * w_rd;
    wire rq_vin = (st == S_STORE);
    wire rq_vout;
    wire signed [7:0] rq_y;
    requant_conv #(.ACC_W(ACC_W), .MQ_BITS(MQ_BITS), .M_Q(M_Q), .RELU(1)) u_rq (
        .clk(clk), .rst(rst), .vin(rq_vin), .acc(acc), .vout(rq_vout), .y(rq_y));

    always @(posedge clk) begin
        if (rst) begin
            st <= S_IDLE; done <= 0; och <= 0; win <= 0; k <= 0; acc <= 0;
            ich <= 0; kr <= 0; kc <= 0; r <= 0; c <= 0; mul_r <= 0;
            acc_we <= 0; y_we <= 0; acc_wa <= 0; acc_wd <= 0; y_wa <= 0; y_wd <= 0;
        end else begin
            acc_we <= 0; y_we <= 0;
            case (st)
                S_IDLE: begin
                    done <= 0;
                    if (start) begin och <= 0; win <= 0; r <= 0; c <= 0; st <= S_BIAS; end
                end
                S_BIAS: st <= S_LOAD;              // b_ra = och issued
                S_LOAD: begin
                    acc <= b_rd;                   // bias data valid
                    k <= 0; ich <= 0; kr <= 0; kc <= 0;
                    st <= S_PIPE;                  // f/w addr for k=0 issued
                end
                S_PIPE: begin
                    mul_r <= mul;                  // capture product of k=0
                    k <= 1;
                    if (kc == K - 1) begin
                        kc <= 0;
                        if (kr == K - 1) begin kr <= 0; ich <= ich + 1; end
                        else kr <= kr + 1;
                    end else kc <= kc + 1;
                    st <= S_MAC;                   // addr for k=1 issued
                end
                S_MAC: begin
                    acc <= acc + {{(ACC_W-16){mul_r[15]}}, mul_r};
                    mul_r <= mul;                  // capture product of k
                    if (kc == K - 1) begin
                        kc <= 0;
                        if (kr == K - 1) begin kr <= 0; ich <= ich + 1; end
                        else kr <= kr + 1;
                    end else kc <= kc + 1;
                    if (k == NK - 1) st <= S_FLUSH;
                    else begin k <= k + 1; st <= S_MAC; end
                end
                S_FLUSH: begin
                    acc <= acc + {{(ACC_W-16){mul_r[15]}}, mul_r};
                    st <= S_STORE;
                end
                S_STORE: begin
                    acc_we <= 1; acc_wa <= oidx; acc_wd <= acc;
                    st <= S_R1;
                end
                S_R1: st <= S_R2;
                S_R2: st <= S_R3;
                S_R3: begin
                    y_we <= 1; y_wa <= oidx; y_wd <= rq_y;
                    if (win == NW - 1) begin
                        win <= 0; r <= 0; c <= 0;
                        if (och == OC - 1) st <= S_DONE;
                        else begin och <= och + 1; st <= S_BIAS; end
                    end else begin
                        win <= win + 1;
                        if (c == WO - 1) begin c <= 0; r <= r + 1; end
                        else c <= c + 1;
                        st <= S_BIAS;
                    end
                end
                S_DONE: begin done <= 1; st <= S_IDLE; end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule
