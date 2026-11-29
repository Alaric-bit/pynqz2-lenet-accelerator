# LeNet 加速器上板包（PYNQ-Z2）

整网整数推理：conv1(1→6,5x5) → 2x2 maxpool → conv2(6→16,5x5) → 2x2 maxpool
→ fc 400→120 → fc 120→84 → fc 84→10 → argmax。权重/bias 烧在 bit 的 BRAM INIT 里，
PS 只写 28x28 int8 图像（1024 字节）。 requant 为 Q44 定点乘 + round-half-up，
与 software/lenet 导出的整数 golden 逐点一致（仿真 8 图全层 PASS）。

## 文件
- lenet_accel.bit / lenet_accel.hwh：overlay（基地址 0x40000000）
- lenet_axi.py：MMIO 驱动（寄存器映射见文件头）
- run_lenet_selftest.py：8 图 argmax 自测 + 图 0 全 10 层回读比对
- board_golden.json：8 图输入、label、图 0 各层 golden（由 work/mk_board_golden.py 生成）

## 板上运行
 scp 整个文件夹到 /home/xilinx/lenet_deploy 后：
   cd /home/xilinx/lenet_deploy
   echo xilinx | sudo -S XILINX_XRT=/usr /usr/local/share/pynq-venv/bin/python3 run_lenet_selftest.py
 系统 python3 没有 pynq，必须用 pynq-venv 且带 XILINX_XRT=/usr（sudo 不继承环境变量）。
 结果打印并写入 board_lenet_selftest_log.txt；全过退出码 0。

## 寄存器（word 偏移）
 0x00 CTRL(bit0 start，写清 sticky) / 0x04 STATUS(bit0 done sticky, bit1 busy)
 0x08 IMG_A / 0x0C IMG_D(int8 低字节)
 0x10 W_SEL / 0x14 W_A / 0x18 W_D；0x1C B_SEL / 0x20 B_A / 0x24 B_D(int32)
 0x28 RD_SEL / 0x2C RD_A / 0x30 RD_D；0x34 ARGMAX
 RD_SEL 0..9 = input/conv1_acc/pool1/conv2_acc/pool2/fc1_acc/fc1_int8/fc2_acc/fc2_int8/logits

## 已验证 / 未验证
 已验证（仿真）：xsim 8 图全 10 层逐点 golden PASS（37.70ms 仿真时间，约 4.7ms/图 @100MHz）。
 已验证（真板 PYNQ-Z2，2026-11-26）：8 图 argmax 全对（7,2,1,0,4,1,4,9），
 图 0 全 10 层 AXI 回读与 golden 0 失配，全程 0.94s；日志 board_lenet_selftest_log.txt。
 bit SHA256 D9455318B9DA78BC12EC482D4BD196ADFE2B87DA8AE226C58F8EF249DE61BCFA。
 时序 post-route WNS +0.391ns / 0 违例 / WHS +0.037ns；LUT 2351(4.42%) / FF 2113 /
 BRAM 41.5 tile(29.64%) / DSP 16(7.27%，仅 requant)。

## 架构要点
- 每引擎一个 8x8 有符号乘法器（fabric LUT，use_dsp=no）分时复用全部 MAC；
  MAC 两级流水：mul_r 寄存乘积，下一拍累加，切断 BRAM→乘→加 单周期长链。
- 地址用计数器递增（ich/kr/kc、r/c、ch/rr/cc），不用常数除法/取模
  （除法链曾造成 35 级逻辑、WNS −11.7ns）。
- requant 为 Q44 乘 + round-half-up + clamp，三级流水（乘积寄存→加半寄存→移位 clamp）；
  32x44 乘法器用 DSP48 级联（全设计 16 DSP，7.27%），MAC 阵列本身 0 DSP。
- 存储全真双口 BRAM：A 口 PS 写/读回，B 口引擎读；权重/bias 走 INIT_FILE 烧进 bit。

## 故障行
- xelab 崩 EXCEPTION_ACCESS_VIOLATION：XSim 2022.2 不允许同一子模块被两个不同父模块例化；
  conv 用独立副本 requant_conv.v（逻辑与 requant_unit.v 相同），勿合并回去。
- fc 状态机 hang：状态寄存器必须 4 bit（S_NEXT=8、S_FLUSH=10），3 bit 会截断回 IDLE。
- 时序违例先查地址链：常数除法/取模会综合出超长 carry 链，改计数器。
- 读回 int8 层要做符号扩展（驱动 s8），acc/logits 层按 signed 32 解释（s32）。
