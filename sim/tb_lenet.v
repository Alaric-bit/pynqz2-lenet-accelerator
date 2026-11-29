// tb_lenet.v - full-network self-check: 8 golden images, every layer compared
// against software integer golden .mem files (round-half-up Q44 requant).
`timescale 1ns/1ps
module tb_lenet;
    reg clk = 0, rst = 1, start = 0;
    always #5 clk = ~clk;
    wire done;
    wire [3:0] argmax;
    reg img_we = 0;
    reg [9:0] img_wa = 0;
    reg [7:0] img_wd = 0;
    lenet_top dut (
        .clk(clk), .rst(rst), .start(start), .done(done),
        .img_we(img_we), .img_wa(img_wa), .img_wd(img_wd),
        .wsel(3'd0), .w_we(1'b0), .w_wa(16'd0), .w_wd(8'd0),
        .bsel(3'd0), .b_we(1'b0), .b_wa(7'd0), .b_wd(32'd0),
        .rdsel(4'd0), .raddr(16'd0), .rdata(), .argmax(argmax));

    localparam G = "D:/fpga_projects/ai_nn_accelerator/software/lenet/golden";
    reg [8*128-1:0] path;
    reg [7:0] e_in [0:1023];
    reg signed [31:0] e_a1 [0:4703];
    reg signed [7:0]  e_p1 [0:1175];
    reg signed [31:0] e_a2 [0:1599];
    reg signed [7:0]  e_p2 [0:399];
    reg signed [31:0] e_a3 [0:119];
    reg signed [7:0]  e_y3 [0:119];
    reg signed [31:0] e_a4 [0:83];
    reg signed [7:0]  e_y4 [0:83];
    reg signed [31:0] e_lg [0:9];
    integer i, img, errs, total_errs;
    integer labels [0:7];

    task cmp32(input integer n, input integer stage);
        begin
            for (i = 0; i < n; i = i + 1) begin
                case (stage)
                    1: if ($signed(dut.u_a1.mem[i]) !== e_a1[i]) begin errs = errs + 1; if (errs < 6) $display("  a1[%0d] dut=%0d exp=%0d", i, $signed(dut.u_a1.mem[i]), e_a1[i]); end
                    3: if ($signed(dut.u_a2.mem[i]) !== e_a2[i]) begin errs = errs + 1; if (errs < 6) $display("  a2[%0d] dut=%0d exp=%0d", i, $signed(dut.u_a2.mem[i]), e_a2[i]); end
                    5: if ($signed(dut.u_a3.mem[i]) !== e_a3[i]) begin errs = errs + 1; if (errs < 6) $display("  a3[%0d] dut=%0d exp=%0d", i, $signed(dut.u_a3.mem[i]), e_a3[i]); end
                    7: if ($signed(dut.u_a4.mem[i]) !== e_a4[i]) begin errs = errs + 1; if (errs < 6) $display("  a4[%0d] dut=%0d exp=%0d", i, $signed(dut.u_a4.mem[i]), e_a4[i]); end
                    9: if ($signed(dut.u_lg.mem[i]) !== e_lg[i]) begin errs = errs + 1; if (errs < 6) $display("  lg[%0d] dut=%0d exp=%0d", i, $signed(dut.u_lg.mem[i]), e_lg[i]); end
                endcase
            end
        end
    endtask
    task cmp8(input integer n, input integer stage);
        begin
            for (i = 0; i < n; i = i + 1) begin
                case (stage)
                    2: if ($signed(dut.u_pm1.mem[i]) !== e_p1[i]) begin errs = errs + 1; if (errs < 6) $display("  p1[%0d] dut=%0d exp=%0d", i, $signed(dut.u_pm1.mem[i]), e_p1[i]); end
                    4: if ($signed(dut.u_pm2.mem[i]) !== e_p2[i]) begin errs = errs + 1; if (errs < 6) $display("  p2[%0d] dut=%0d exp=%0d", i, $signed(dut.u_pm2.mem[i]), e_p2[i]); end
                    6: if ($signed(dut.u_y3.mem[i]) !== e_y3[i]) begin errs = errs + 1; if (errs < 6) $display("  y3[%0d] dut=%0d exp=%0d", i, $signed(dut.u_y3.mem[i]), e_y3[i]); end
                    8: if ($signed(dut.u_y4.mem[i]) !== e_y4[i]) begin errs = errs + 1; if (errs < 6) $display("  y4[%0d] dut=%0d exp=%0d", i, $signed(dut.u_y4.mem[i]), e_y4[i]); end
                endcase
            end
        end
    endtask

    task run_img(input integer idx, input integer label);
        begin
            errs = 0;
            $sformat(path, "%0s/img%0d_label%0d/input_int8.mem", G, idx, label);
            $readmemh(path, e_in);
            for (i = 0; i < 1024; i = i + 1) begin
                @(negedge clk); img_we = 1; img_wa = i; img_wd = e_in[i];
            end
            @(negedge clk); img_we = 0;
            @(negedge clk); start = 1;
            @(negedge clk); start = 0;
            wait (done == 1);
            @(negedge clk);
            $sformat(path, "%0s/img%0d_label%0d/conv1_acc_int32.mem", G, idx, label); $readmemh(path, e_a1);
            $sformat(path, "%0s/img%0d_label%0d/pool1_int8.mem", G, idx, label);     $readmemh(path, e_p1);
            $sformat(path, "%0s/img%0d_label%0d/conv2_acc_int32.mem", G, idx, label); $readmemh(path, e_a2);
            $sformat(path, "%0s/img%0d_label%0d/pool2_int8.mem", G, idx, label);     $readmemh(path, e_p2);
            $sformat(path, "%0s/img%0d_label%0d/fc1_acc_int32.mem", G, idx, label);  $readmemh(path, e_a3);
            $sformat(path, "%0s/img%0d_label%0d/fc1_int8.mem", G, idx, label);       $readmemh(path, e_y3);
            $sformat(path, "%0s/img%0d_label%0d/fc2_acc_int32.mem", G, idx, label);  $readmemh(path, e_a4);
            $sformat(path, "%0s/img%0d_label%0d/fc2_int8.mem", G, idx, label);       $readmemh(path, e_y4);
            $sformat(path, "%0s/img%0d_label%0d/logits_int32.mem", G, idx, label);   $readmemh(path, e_lg);
            cmp32(4704, 1); cmp8(1176, 2); cmp32(1600, 3); cmp8(400, 4);
            cmp32(120, 5);  cmp8(120, 6);  cmp32(84, 7);   cmp8(84, 8);
            cmp32(10, 9);
            if (argmax !== label[3:0]) begin
                errs = errs + 1;
                $display("  argmax dut=%0d exp=%0d", argmax, label);
            end
            total_errs = total_errs + errs;
            if (errs == 0) $display("IMG%0d label=%0d : ALL LAYERS PASS (argmax=%0d)", idx, label, argmax);
            else $display("IMG%0d label=%0d : %0d MISMATCHES", idx, label, errs);
        end
    endtask

    initial begin
        labels[0]=7; labels[1]=2; labels[2]=1; labels[3]=0;
        labels[4]=4; labels[5]=1; labels[6]=4; labels[7]=9;
        total_errs = 0;
        repeat (5) @(negedge clk);
        rst = 0;
        for (img = 0; img < 8; img = img + 1) run_img(img, labels[img]);
        $display("=================================================");
        if (total_errs == 0) $display("FULL-NET SELF-TEST PASSED: 8 images, all layers match golden");
        else $display("FULL-NET SELF-TEST FAILED: %0d mismatches", total_errs);
        $display("=================================================");
        $finish;
    end
    initial begin
        #500000000;
        $display("TIMEOUT");
        $finish;
    end
endmodule
