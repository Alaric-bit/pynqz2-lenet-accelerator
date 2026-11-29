// lenet_top.v - full LeNet-5 ReLU variant integer inference on PL.
// conv1(1->6,5x5,32x32) -> pool -> conv2(6->16,5x5,14x14) -> pool
// -> fc 400->120 -> fc 120->84 -> fc 84->10 -> argmax.
// All storage true dual-port BRAM; weights/bias baked via INIT files,
// image written by PS. Requant Q44 round-half-up matches software golden.
module lenet_top #(
    parameter IMG_INIT = "",
    parameter SW = "D:/fpga_projects/ai_nn_accelerator/software/lenet"
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        start,
    output reg         done,
    // PS write ports
    input  wire        img_we,
    input  wire [9:0]  img_wa,
    input  wire [7:0]  img_wd,
    input  wire [2:0]  wsel,
    input  wire        w_we,
    input  wire [15:0] w_wa,
    input  wire [7:0]  w_wd,
    input  wire [2:0]  bsel,
    input  wire        b_we,
    input  wire [6:0]  b_wa,
    input  wire [31:0] b_wd,
    // PS read port
    input  wire [3:0]  rdsel,
    input  wire [15:0] raddr,
    output wire [31:0] rdata,
    output wire [3:0]  argmax
);
    localparam MQ = 44;
    // ---------------- engine interface wires ----------------
    wire [31:0] c1_f_ra, c1_w_ra, c1_b_ra, c2_f_ra, c2_w_ra, c2_b_ra;
    wire [31:0] f1_x_ra, f1_w_ra, f1_b_ra, f2_x_ra, f2_w_ra, f2_b_ra, f3_x_ra, f3_w_ra, f3_b_ra;
    wire [31:0] p1_x_ra, p2_x_ra;
    wire c1_done, c2_done, p1_done, p2_done, f1_done, f2_done, f3_done;
    wire c1_acc_we, c1_y_we, c2_acc_we, c2_y_we, p1_p_we, p2_p_we;
    wire f1_acc_we, f1_y_we, f2_acc_we, f2_y_we, f3_acc_we;
    wire [31:0] c1_acc_wa, c1_y_wa, c2_acc_wa, c2_y_wa, p1_p_wa, p2_p_wa;
    wire [31:0] f1_acc_wa, f1_y_wa, f2_acc_wa, f2_y_wa, f3_acc_wa;
    wire signed [31:0] c1_acc_wd, c2_acc_wd, f1_acc_wd, f2_acc_wd, f3_acc_wd;
    wire signed [7:0] c1_y_wd, c2_y_wd, p1_p_wd, p2_p_wd, f1_y_wd, f2_y_wd;
    reg [6:0] eng_start;
    reg [3:0] am_i;
    wire [31:0] am_ra = am_i;
    reg am_start_r;

    // ---------------- memories ----------------
    wire [7:0] img_da, img_db;
    bram_sdp #(.AW(10), .DW(8), .INIT_FILE(IMG_INIT)) u_img (
        .clk(clk), .we(img_we), .wa(img_wa), .wd(img_wd),
        .ra(raddr[9:0]), .da(img_da), .rb(c1_f_ra), .db(img_db));
    wire [7:0] w1_da, w1_db, w2_da, w2_db, w3_da, w3_db, w4_da, w4_db, w5_da, w5_db;
    bram_sdp #(.AW(8),  .DW(8), .INIT_FILE({SW, "/weights/conv1_w.mem"})) u_w1 (
        .clk(clk), .we(w_we && wsel==0), .wa(w_wa[7:0]),  .wd(w_wd), .ra(raddr[7:0]),  .da(w1_da), .rb(c1_w_ra), .db(w1_db));
    bram_sdp #(.AW(12), .DW(8), .INIT_FILE({SW, "/weights/conv2_w.mem"})) u_w2 (
        .clk(clk), .we(w_we && wsel==1), .wa(w_wa[11:0]), .wd(w_wd), .ra(raddr[11:0]), .da(w2_da), .rb(c2_w_ra), .db(w2_db));
    bram_sdp #(.AW(16), .DW(8), .INIT_FILE({SW, "/weights/fc1_w.mem"})) u_w3 (
        .clk(clk), .we(w_we && wsel==2), .wa(w_wa[15:0]), .wd(w_wd), .ra(raddr[15:0]), .da(w3_da), .rb(f1_w_ra), .db(w3_db));
    bram_sdp #(.AW(14), .DW(8), .INIT_FILE({SW, "/weights/fc2_w.mem"})) u_w4 (
        .clk(clk), .we(w_we && wsel==3), .wa(w_wa[13:0]), .wd(w_wd), .ra(raddr[13:0]), .da(w4_da), .rb(f2_w_ra), .db(w4_db));
    bram_sdp #(.AW(10), .DW(8), .INIT_FILE({SW, "/weights/fc3_w.mem"})) u_w5 (
        .clk(clk), .we(w_we && wsel==4), .wa(w_wa[9:0]),  .wd(w_wd), .ra(raddr[9:0]),  .da(w5_da), .rb(f3_w_ra), .db(w5_db));
    wire [31:0] b1_da, b1_db, b2_da, b2_db, b3_da, b3_db, b4_da, b4_db, b5_da, b5_db;
    bram_sdp #(.AW(3), .DW(32), .INIT_FILE({SW, "/biases/conv1_b.mem"})) u_b1 (
        .clk(clk), .we(b_we && bsel==0), .wa(b_wa[2:0]), .wd(b_wd), .ra(raddr[2:0]), .da(b1_da), .rb(c1_b_ra), .db(b1_db));
    bram_sdp #(.AW(4), .DW(32), .INIT_FILE({SW, "/biases/conv2_b.mem"})) u_b2 (
        .clk(clk), .we(b_we && bsel==1), .wa(b_wa[3:0]), .wd(b_wd), .ra(raddr[3:0]), .da(b2_da), .rb(c2_b_ra), .db(b2_db));
    bram_sdp #(.AW(7), .DW(32), .INIT_FILE({SW, "/biases/fc1_b.mem"})) u_b3 (
        .clk(clk), .we(b_we && bsel==2), .wa(b_wa[6:0]), .wd(b_wd), .ra(raddr[6:0]), .da(b3_da), .rb(f1_b_ra), .db(b3_db));
    bram_sdp #(.AW(7), .DW(32), .INIT_FILE({SW, "/biases/fc2_b.mem"})) u_b4 (
        .clk(clk), .we(b_we && bsel==3), .wa(b_wa[6:0]), .wd(b_wd), .ra(raddr[6:0]), .da(b4_da), .rb(f2_b_ra), .db(b4_db));
    bram_sdp #(.AW(4), .DW(32), .INIT_FILE({SW, "/biases/fc3_b.mem"})) u_b5 (
        .clk(clk), .we(b_we && bsel==4), .wa(b_wa[3:0]), .wd(b_wd), .ra(raddr[3:0]), .da(b5_da), .rb(f3_b_ra), .db(b5_db));
    wire [31:0] a1_da, a2_da, a3_da, a4_da, lg_da, lg_db;
    wire [7:0] y1_da, y1_db, p1_da, p1_db, y2_da, y2_db, p2_da, p2_db, y3_da, y3_db, y4_da, y4_db;
    bram_sdp #(.AW(13), .DW(32)) u_a1 (.clk(clk), .we(c1_acc_we), .wa(c1_acc_wa[12:0]), .wd(c1_acc_wd), .ra(raddr[12:0]), .da(a1_da), .rb(13'd0), .db());
    bram_sdp #(.AW(13), .DW(8))  u_y1 (.clk(clk), .we(c1_y_we),   .wa(c1_y_wa[12:0]),   .wd(c1_y_wd),   .ra(raddr[12:0]), .da(y1_da), .rb(p1_x_ra), .db(y1_db));
    bram_sdp #(.AW(11), .DW(8))  u_pm1 (.clk(clk), .we(p1_p_we),   .wa(p1_p_wa[10:0]),   .wd(p1_p_wd),   .ra(raddr[10:0]), .da(p1_da), .rb(c2_f_ra), .db(p1_db));
    bram_sdp #(.AW(11), .DW(32)) u_a2 (.clk(clk), .we(c2_acc_we), .wa(c2_acc_wa[10:0]), .wd(c2_acc_wd), .ra(raddr[10:0]), .da(a2_da), .rb(11'd0), .db());
    bram_sdp #(.AW(11), .DW(8))  u_y2 (.clk(clk), .we(c2_y_we),   .wa(c2_y_wa[10:0]),   .wd(c2_y_wd),   .ra(raddr[10:0]), .da(y2_da), .rb(p2_x_ra), .db(y2_db));
    bram_sdp #(.AW(9),  .DW(8))  u_pm2 (.clk(clk), .we(p2_p_we),   .wa(p2_p_wa[8:0]),    .wd(p2_p_wd),   .ra(raddr[8:0]),  .da(p2_da), .rb(f1_x_ra), .db(p2_db));
    bram_sdp #(.AW(7),  .DW(32)) u_a3 (.clk(clk), .we(f1_acc_we), .wa(f1_acc_wa[6:0]),  .wd(f1_acc_wd), .ra(raddr[6:0]),  .da(a3_da), .rb(7'd0), .db());
    bram_sdp #(.AW(7),  .DW(8))  u_y3 (.clk(clk), .we(f1_y_we),   .wa(f1_y_wa[6:0]),    .wd(f1_y_wd),   .ra(raddr[6:0]),  .da(y3_da), .rb(f2_x_ra), .db(y3_db));
    bram_sdp #(.AW(7),  .DW(32)) u_a4 (.clk(clk), .we(f2_acc_we), .wa(f2_acc_wa[6:0]),  .wd(f2_acc_wd), .ra(raddr[6:0]),  .da(a4_da), .rb(7'd0), .db());
    bram_sdp #(.AW(7),  .DW(8))  u_y4 (.clk(clk), .we(f2_y_we),   .wa(f2_y_wa[6:0]),    .wd(f2_y_wd),   .ra(raddr[6:0]),  .da(y4_da), .rb(f3_x_ra), .db(y4_db));
    bram_sdp #(.AW(4),  .DW(32)) u_lg (.clk(clk), .we(f3_acc_we), .wa(f3_acc_wa[3:0]),  .wd(f3_acc_wd), .ra(raddr[3:0]),  .da(lg_da), .rb(am_ra), .db(lg_db));

    // ---------------- engines ----------------
    conv_engine #(.K(5), .IC(1), .OC(6), .IW(32), .IH(32), .M_Q(44'd28774422716)) u_c1 (
        .clk(clk), .rst(rst), .start(eng_start[0]), .done(c1_done),
        .f_ra(c1_f_ra), .f_rd(img_db), .w_ra(c1_w_ra), .w_rd(w1_db), .b_ra(c1_b_ra), .b_rd(b1_db),
        .acc_we(c1_acc_we), .acc_wa(c1_acc_wa), .acc_wd(c1_acc_wd),
        .y_we(c1_y_we), .y_wa(c1_y_wa), .y_wd(c1_y_wd));
    pool_engine #(.C(6), .H(28), .W(28)) u_p1 (
        .clk(clk), .rst(rst), .start(eng_start[1]), .done(p1_done),
        .x_ra(p1_x_ra), .x_rd(y1_db), .p_we(p1_p_we), .p_wa(p1_p_wa), .p_wd(p1_p_wd));
    conv_engine #(.K(5), .IC(6), .OC(16), .IW(14), .IH(14), .M_Q(44'd29188560440)) u_c2 (
        .clk(clk), .rst(rst), .start(eng_start[2]), .done(c2_done),
        .f_ra(c2_f_ra), .f_rd(p1_db), .w_ra(c2_w_ra), .w_rd(w2_db), .b_ra(c2_b_ra), .b_rd(b2_db),
        .acc_we(c2_acc_we), .acc_wa(c2_acc_wa), .acc_wd(c2_acc_wd),
        .y_we(c2_y_we), .y_wa(c2_y_wa), .y_wd(c2_y_wd));
    pool_engine #(.C(16), .H(10), .W(10)) u_p2 (
        .clk(clk), .rst(rst), .start(eng_start[3]), .done(p2_done),
        .x_ra(p2_x_ra), .x_rd(y2_db), .p_we(p2_p_we), .p_wa(p2_p_wa), .p_wd(p2_p_wd));
    fc_engine #(.NIN(400), .NOUT(120), .M_Q(44'd33923153094), .REQUANT(1), .RELU(1)) u_f1 (
        .clk(clk), .rst(rst), .start(eng_start[4]), .done(f1_done),
        .x_ra(f1_x_ra), .x_rd(p2_db), .w_ra(f1_w_ra), .w_rd(w3_db), .b_ra(f1_b_ra), .b_rd(b3_db),
        .acc_we(f1_acc_we), .acc_wa(f1_acc_wa), .acc_wd(f1_acc_wd),
        .y_we(f1_y_we), .y_wa(f1_y_wa), .y_wd(f1_y_wd));
    fc_engine #(.NIN(120), .NOUT(84), .M_Q(44'd38267201211), .REQUANT(1), .RELU(1)) u_f2 (
        .clk(clk), .rst(rst), .start(eng_start[5]), .done(f2_done),
        .x_ra(f2_x_ra), .x_rd(y3_db), .w_ra(f2_w_ra), .w_rd(w4_db), .b_ra(f2_b_ra), .b_rd(b4_db),
        .acc_we(f2_acc_we), .acc_wa(f2_acc_wa), .acc_wd(f2_acc_wd),
        .y_we(f2_y_we), .y_wa(f2_y_wa), .y_wd(f2_y_wd));
    fc_engine #(.NIN(84), .NOUT(10), .REQUANT(0), .RELU(0)) u_f3 (
        .clk(clk), .rst(rst), .start(eng_start[6]), .done(f3_done),
        .x_ra(f3_x_ra), .x_rd(y4_db), .w_ra(f3_w_ra), .w_rd(w5_db), .b_ra(f3_b_ra), .b_rd(b5_db),
        .acc_we(f3_acc_we), .acc_wa(f3_acc_wa), .acc_wd(f3_acc_wd),
        .y_we(), .y_wa(), .y_wd());

    // ---------------- argmax over 10 logits ----------------
    reg [1:0] am_st;
    reg [3:0] am_idx;
    reg signed [31:0] am_best;
    reg am_done;
    always @(posedge clk) begin
        if (rst) begin
            am_st <= 0; am_i <= 0; am_idx <= 0; am_best <= 0; am_done <= 0;
        end else begin
            am_done <= 0;
            case (am_st)
                0: if (am_start_r) begin am_i <= 0; am_st <= 1; end
                1: am_st <= 2;                       // lg rb = am_i issued
                2: begin
                    if (am_i == 0 || $signed(lg_db) > am_best) begin
                        am_best <= $signed(lg_db); am_idx <= am_i;
                    end
                    if (am_i == 9) am_st <= 3;
                    else begin am_i <= am_i + 1; am_st <= 1; end
                end
                3: begin am_done <= 1; am_st <= 0; end
                default: am_st <= 0;
            endcase
        end
    end
    assign argmax = am_idx;

    // ---------------- sequencer ----------------
    reg [3:0] stage;
    reg running;
    always @(posedge clk) begin
        if (rst) begin
            stage <= 0; running <= 0; eng_start <= 0; done <= 0; am_start_r <= 0;
        end else begin
            eng_start <= 0; done <= 0; am_start_r <= 0;
            if (!running) begin
                if (start) begin running <= 1; stage <= 0; eng_start <= 7'b0000001; end
            end else begin
                case (stage)
                    0: if (c1_done) begin stage <= 1; eng_start <= 7'b0000010; end
                    1: if (p1_done) begin stage <= 2; eng_start <= 7'b0000100; end
                    2: if (c2_done) begin stage <= 3; eng_start <= 7'b0001000; end
                    3: if (p2_done) begin stage <= 4; eng_start <= 7'b0010000; end
                    4: if (f1_done) begin stage <= 5; eng_start <= 7'b0100000; end
                    5: if (f2_done) begin stage <= 6; eng_start <= 7'b1000000; end
                    6: if (f3_done) begin stage <= 7; am_start_r <= 1; end
                    7: if (am_done) begin running <= 0; done <= 1; end
                    default: running <= 0;
                endcase
            end
        end
    end

    // ---------------- PS read mux (sign-extend int8) ----------------
    reg [31:0] rd_mux;
    always @(*) begin
        case (rdsel)
            0: rd_mux = {{24{img_da[7]}}, img_da};
            1: rd_mux = a1_da;
            2: rd_mux = {{24{p1_da[7]}}, p1_da};
            3: rd_mux = a2_da;
            4: rd_mux = {{24{p2_da[7]}}, p2_da};
            5: rd_mux = a3_da;
            6: rd_mux = {{24{y3_da[7]}}, y3_da};
            7: rd_mux = a4_da;
            8: rd_mux = {{24{y4_da[7]}}, y4_da};
            9: rd_mux = lg_da;
            default: rd_mux = 32'd0;
        endcase
    end
    assign rdata = rd_mux;
endmodule
