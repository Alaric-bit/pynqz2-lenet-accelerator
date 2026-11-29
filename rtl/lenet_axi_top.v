// lenet_axi_top.v - AXI-Lite slave wrapper for lenet_top (PYNQ PS side).
// Register map (word offsets from base):
//  0x00 CTRL   W: bit0=start pulse; any write clears sticky done/started
//  0x04 STATUS R: bit0=done sticky, bit1=busy
//  0x08 IMG_A  W: image write address (0..1023)
//  0x0C IMG_D  W: image write data (int8 in low byte), commits write
//  0x10 W_SEL  W: weight mem select 0..4 (conv1,conv2,fc1,fc2,fc3)
//  0x14 W_A    W: weight write address
//  0x18 W_D    W: weight write data (int8 low byte), commits write
//  0x1C B_SEL  W: bias mem select 0..4
//  0x20 B_A    W: bias write address
//  0x24 B_D    W: bias write data (int32), commits write
//  0x28 RD_SEL W: readback select 0..9
//       0 input,1 conv1_acc,2 pool1,3 conv2_acc,4 pool2,
//       5 fc1_acc,6 fc1_int8,7 fc2_acc,8 fc2_int8,9 logits
//  0x2C RD_A   W: readback address
//  0x30 RD_D   R: readback data (BRAM port A, 1-cycle latency already settled)
//  0x34 ARGMAX R: predicted class 0..9
// Write commit uses captured AW/W values (aw_hs && w_hs && !bvalid), the same
// race-free scheme validated on the demo accelerator (14/14 board self-test).
module lenet_axi_top #(
    parameter IMG_INIT = "",
    parameter SW = "D:/fpga_projects/ai_nn_accelerator/software/lenet"
)(
    input  wire        s_axi_aclk,
    input  wire        s_axi_aresetn,
    input  wire [31:0] s_axi_awaddr,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output reg  [1:0]  s_axi_bresp,
    output reg         s_axi_bvalid,
    input  wire        s_axi_bready,
    input  wire [31:0] s_axi_araddr,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output reg  [31:0] s_axi_rdata,
    output reg  [1:0]  s_axi_rresp,
    output reg         s_axi_rvalid,
    input  wire        s_axi_rready
);
    wire rst = ~s_axi_aresetn;

    // ---------------- write channel capture ----------------
    reg        aw_hold, w_hold;
    reg [31:0] aw_c, w_c;
    assign s_axi_awready = ~aw_hold;
    assign s_axi_wready  = ~w_hold;
    wire commit = aw_hold && w_hold && ~s_axi_bvalid;
    wire [5:0] wword = aw_c[7:2];

    // ---------------- register file ----------------
    reg        start_pulse;
    reg        done_sticky, started;
    reg [9:0]  img_a;
    reg        img_we;
    reg [7:0]  img_wd;
    reg [2:0]  wsel;
    reg [15:0] w_a;
    reg        w_we;
    reg [7:0]  w_wd;
    reg [2:0]  bsel;
    reg [6:0]  b_a;
    reg        b_we;
    reg [31:0] b_wd;
    reg [3:0]  rdsel;
    reg [15:0] raddr;

    wire        net_done;
    wire [31:0] net_rdata;
    wire [3:0]  net_argmax;

    always @(posedge s_axi_aclk) begin
        if (rst) begin
            aw_hold <= 0; w_hold <= 0; aw_c <= 0; w_c <= 0;
            s_axi_bvalid <= 0; s_axi_bresp <= 0;
            start_pulse <= 0; done_sticky <= 0; started <= 0;
            img_a <= 0; img_we <= 0; img_wd <= 0;
            wsel <= 0; w_a <= 0; w_we <= 0; w_wd <= 0;
            bsel <= 0; b_a <= 0; b_we <= 0; b_wd <= 0;
            rdsel <= 0; raddr <= 0;
        end else begin
            start_pulse <= 0; img_we <= 0; w_we <= 0; b_we <= 0;
            if (s_axi_awvalid && s_axi_awready) begin aw_c <= s_axi_awaddr; aw_hold <= 1; end
            if (s_axi_wvalid  && s_axi_wready ) begin w_c  <= s_axi_wdata;  w_hold  <= 1; end
            if (commit) begin
                aw_hold <= 0; w_hold <= 0;
                s_axi_bvalid <= 1; s_axi_bresp <= 0;
                case (wword)
                    6'd0: begin
                        start_pulse <= w_c[0];
                        started     <= w_c[0];
                        done_sticky <= 0;
                    end
                    6'd2:  img_a <= w_c[9:0];
                    6'd3:  begin img_we <= 1; img_wd <= w_c[7:0]; end
                    6'd4:  wsel <= w_c[2:0];
                    6'd5:  w_a  <= w_c[15:0];
                    6'd6:  begin w_we <= 1; w_wd <= w_c[7:0]; end
                    6'd7:  bsel <= w_c[2:0];
                    6'd8:  b_a  <= w_c[6:0];
                    6'd9:  begin b_we <= 1; b_wd <= w_c; end
                    6'd10: rdsel <= w_c[3:0];
                    6'd11: raddr <= w_c[15:0];
                    default: ;
                endcase
            end else if (net_done) begin
                done_sticky <= 1;
            end
            if (s_axi_bvalid && s_axi_bready) s_axi_bvalid <= 0;
        end
    end
    // img/w/b write addresses come from the captured address registers
    wire [9:0]  img_wa = img_a;
    wire [15:0] w_wa   = w_a;
    wire [6:0]  b_wa   = b_a;

    // ---------------- read channel ----------------
    assign s_axi_arready = ~s_axi_rvalid;
    wire [5:0] rword = s_axi_araddr[7:2];
    reg [31:0] rmux;
    always @(*) begin
        case (rword)
            6'd1:  rmux = {30'd0, (started & ~done_sticky), done_sticky};
            6'd12: rmux = net_rdata;
            6'd13: rmux = {28'd0, net_argmax};
            default: rmux = 32'd0;
        endcase
    end
    always @(posedge s_axi_aclk) begin
        if (rst) begin
            s_axi_rvalid <= 0; s_axi_rdata <= 0; s_axi_rresp <= 0;
        end else begin
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rdata  <= rmux;
                s_axi_rresp  <= 0;
                s_axi_rvalid <= 1;
            end else if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 0;
            end
        end
    end

    // ---------------- network ----------------
    lenet_top #(.IMG_INIT(IMG_INIT), .SW(SW)) u_net (
        .clk(s_axi_aclk), .rst(rst), .start(start_pulse), .done(net_done),
        .img_we(img_we), .img_wa(img_wa), .img_wd(img_wd),
        .wsel(wsel), .w_we(w_we), .w_wa(w_wa), .w_wd(w_wd),
        .bsel(bsel), .b_we(b_we), .b_wa(b_wa), .b_wd(b_wd),
        .rdsel(rdsel), .raddr(raddr), .rdata(net_rdata), .argmax(net_argmax));
endmodule
