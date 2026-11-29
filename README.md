# LeNet CNN Accelerator on PYNQ-Z2 (Xilinx Zynq-7000 XC7Z020)

A full-integer LeNet inference pipeline written from scratch in Verilog HDL, integrated with the Zynq PS over a self-written AXI4-Lite slave, and verified end to end on a physical PYNQ-Z2 board. Independent project, ongoing.

## Results (measured, not estimated)

| Item | Value | Evidence |
|---|---|---|
| Functional simulation | 8 MNIST images x 10 layers, every point matches the software integer golden; argmax 7,2,1,0,4,1,4,9 | `sim/tb_lenet.v`, XSim self-checking |
| Post-route timing @ 100 MHz | WNS +0.391 ns, TNS 0, 0 failing endpoints, WHS +0.037 ns | `docs/lenet_timing.rpt` |
| Post-route utilization | LUT 2351 (4.42%), FF 2113 (1.99%), BRAM 41.5 tiles (29.64%), DSP 16 (7.27%, requant only; MAC array is fabric) | `docs/lenet_utilization_flat.rpt` |
| On-board end-to-end | 8/8 images classified correctly; all 10 layers of image 0 read back over AXI match golden with 0 mismatches; 0.94 s total | `docs/board_lenet_selftest_log.txt` |
| Bitstream | `deploy/lenet_accel.bit`, SHA256 D9455318B9DA78BC12EC482D4BD196ADFE2B87DA8AE226C58F8EF249DE61BCFA | |

## Architecture

Pipeline: conv1 (1->6, 5x5, 32x32) -> 2x2 max-pool -> conv2 (6->16, 5x5, 14x14) -> 2x2 max-pool -> FC 400->120 -> FC 120->84 -> FC 84->10 -> argmax. int8 activations, int32 accumulators; fc3 outputs int32 logits (no requant).

- One 8x8 signed multiplier per engine (`rtl/conv_engine.v`, `rtl/fc_engine.v`) time-multiplexes all MACs in fabric (`use_dsp="no"`); MAC is two-stage pipelined (registered product, then accumulate).
- Addresses come from incrementing counters (ich/kr/kc, r/c, ch/rr/cc), never constant division/modulo, which otherwise synthesizes into 35-level carry chains.
- Requantizer (`rtl/requant_unit.v`, `rtl/requant_conv.v`): y = clip(floor(acc*M + 0.5)), M a Q44 fixed-point multiplier; three pipeline stages (product register, add-half register, shift+clamp); 32x44 multiply maps to DSP48 cascades (the only 16 DSPs in the design).
- Storage: true dual-port Block RAM (`rtl/bram_sdp.v`), port A for PS write/read-back, port B for engine reads (1-cycle latency). Weights and biases are baked into the bitstream via INIT_FILE; the PS only writes the 1024-byte image.
- `rtl/lenet_axi_top.v`: AXI4-Lite slave wrapper. Write-commit uses independently captured AW/W handshakes (fixes a real-interconnect write race); done is a sticky status bit.

### AXI register map (base 0x40000000, word offsets)

| Offset | Register | Notes |
|---|---|---|
| 0x00 | CTRL | bit0 start pulse; any write clears sticky/started |
| 0x04 | STATUS | bit0 done (sticky), bit1 busy |
| 0x08 / 0x0C | IMG_A / IMG_D | int8 image write port |
| 0x10 / 0x14 / 0x18 | W_SEL / W_A / W_D | weight write port |
| 0x1C / 0x20 / 0x24 | B_SEL / B_A / B_D | int32 bias write port |
| 0x28 / 0x2C / 0x30 | RD_SEL / RD_A / RD_D | layer read-back; RD_SEL 0..9 = input, conv1_acc, pool1, conv2_acc, pool2, fc1_acc, fc1_int8, fc2_acc, fc2_int8, logits |
| 0x34 | ARGMAX | classification result |

## Repository layout

- `rtl/` synthesisable Verilog (8 files)
- `sim/tb_lenet.v` self-checking testbench, 8 images x 10 layers
- `sw/` PYNQ driver (`lenet_axi.py`), board self-test (`run_lenet_selftest.py`), golden export (`mk_board_golden.py`), SSH deploy helper (`deploy_and_test_lenet.py`), `board_golden.json`
- `deploy/` bitstream + hwh + board-side README
- `docs/` post-route timing / utilization reports, board self-test log
- `constrs/lenet_axi.xdc`, `scripts/run_lenet_impl.tcl` (Vivado 2022.2 batch build), `scripts/refresh_lenet_deploy.ps1`

## Reproducing

Simulation (Vivado 2022.2):

```
xvlog rtl/*.v sim/tb_lenet.v
xelab tb_lenet -s tb
xsim tb -R
```

Implementation: `vivado -mode batch -source scripts/run_lenet_impl.tcl` (creates the PS + interconnect + reset Block Design, assigns 0x40000000/0x1000, runs Performance_ExtraTimingOpt, writes bitstream).

Board: copy `deploy/` to the PYNQ-Z2, then run the self-test with the PYNQ venv Python and XRT environment (see `deploy/README.md`); expected output is 8/8 argmax PASS and 0 layer mismatches.

## Known tool workaround

XSim 2022.2 `xelab` crashes (EXCEPTION_ACCESS_VIOLATION) when the same submodule is instantiated by two different parent modules. `rtl/requant_conv.v` is a logic-identical copy of `requant_unit.v` used only by the convolution engines to avoid this. Do not merge the two files back.

## Status and scope

Verified: simulation, post-route timing/utilization, on-board end-to-end inference (8 images). Not done: on-screen live demo, camera input, trainable version. An earlier 0-DSP conv+pool demo version (14/14 board checks) lives in a separate companion repository (to be published).

License: to be added by the author before public release.

Contact: Yun Zhihai, YunZhihai2004@outlook.com