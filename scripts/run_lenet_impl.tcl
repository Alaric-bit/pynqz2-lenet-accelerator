# ============================================================
# run_lenet_impl.tcl
# PYNQ-Z2 overlay: Zynq PS (M_AXI_GP0) -> AXI Interconnect ->
# lenet_axi_top (full LeNet integer accelerator, weights baked in BRAM INIT).
# FCLK0 = 100 MHz. Synthesize, place&route, bitstream, reports.
# ============================================================

set SRC "D:/fpga_projects/ai_nn_lenet/srcs"
set PRJ "D:/fpga_projects/ai_nn_lenet/lenet_axi"

# ---------- 1. create project ----------
create_project lenet_axi $PRJ -part xc7z020clg400-1 -force
set_property target_language Verilog [current_project]

# ---------- 2. add RTL sources ----------
add_files -norecurse [list \
  "$SRC/bram_sdp.v" \
  "$SRC/requant_unit.v" \
  "$SRC/requant_conv.v" \
  "$SRC/conv_engine.v" \
  "$SRC/pool_engine.v" \
  "$SRC/fc_engine.v" \
  "$SRC/lenet_top.v" \
  "$SRC/lenet_axi_top.v" \
]
update_compile_order -fileset sources_1

# ---------- 3. block design ----------
create_bd_design "design_1"

create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 processing_system7_0
set_property -dict [list \
  CONFIG.PCW_USE_M_AXI_GP0 {1} \
  CONFIG.PCW_EN_CLK0_PORT {1} \
  CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100.000000} \
  CONFIG.PCW_FCLK0_PERIPHERAL_FREQMHZ {100.000000} \
  CONFIG.PCW_USE_RESET0 {1} \
  CONFIG.PCW_UART1_PERIPHERAL_ENABLE {1} \
  CONFIG.PCW_UART1_UART1_IO {MIO 48 .. 49} \
  CONFIG.PCW_SD0_PERIPHERAL_ENABLE {1} \
  CONFIG.PCW_SD0_SD0_IO {MIO 40 .. 45} \
  CONFIG.PCW_QSPI_PERIPHERAL_ENABLE {1} \
  CONFIG.PCW_QSPI_QSPI_IO {MIO 1 .. 6} \
  CONFIG.PCW_ENET0_PERIPHERAL_ENABLE {1} \
  CONFIG.PCW_ENET0_ENET0_IO {MIO 16 .. 27} \
  CONFIG.PCW_USB0_PERIPHERAL_ENABLE {1} \
  CONFIG.PCW_USB0_USB0_IO {MIO 28 .. 39} \
  CONFIG.PCW_PRESET_BANK0_VOLTAGE {LVCMOS 3.3V} \
  CONFIG.PCW_PRESET_BANK1_VOLTAGE {LVCMOS 1.8V} \
  CONFIG.PCW_UIPARAM_DDR_PARTNO {MT41K512M16 HA-125} \
  CONFIG.PCW_UIPARAM_DDR_SPEED_BIN {DDR3_1066F} \
  CONFIG.PCW_UIPARAM_DDR_DRAM_WIDTH {16 Bits} \
  CONFIG.PCW_UIPARAM_DDR_BUS_WIDTH {16 Bit} \
  CONFIG.PCW_UIPARAM_DDR_T_RCD {7} \
  CONFIG.PCW_UIPARAM_DDR_T_RP {7} \
  CONFIG.PCW_UIPARAM_DDR_CL {7} \
  CONFIG.PCW_UIPARAM_DDR_CWL {6} \
] [get_bd_cells processing_system7_0]

create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 axi_interconnect_0
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] [get_bd_cells axi_interconnect_0]

create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_0

create_bd_cell -type module -reference lenet_axi_top lenet_axi_top_0

# ---------- 4. connections ----------
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins axi_interconnect_0/ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins axi_interconnect_0/S00_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins axi_interconnect_0/M00_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins lenet_axi_top_0/s_axi_aclk]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins proc_sys_reset_0/slowest_sync_clk]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins processing_system7_0/M_AXI_GP0_ACLK]

connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins proc_sys_reset_0/ext_reset_in]
connect_bd_net [get_bd_pins proc_sys_reset_0/interconnect_aresetn] [get_bd_pins axi_interconnect_0/ARESETN]
connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] [get_bd_pins axi_interconnect_0/S00_ARESETN]
connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] [get_bd_pins axi_interconnect_0/M00_ARESETN]
connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] [get_bd_pins lenet_axi_top_0/s_axi_aresetn]

connect_bd_intf_net [get_bd_intf_pins processing_system7_0/M_AXI_GP0] [get_bd_intf_pins axi_interconnect_0/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_interconnect_0/M00_AXI] [get_bd_intf_pins lenet_axi_top_0/S_AXI]

make_bd_intf_pins_external [get_bd_intf_pins processing_system7_0/FIXED_IO]

# ---------- 5. validate & generate ----------
assign_bd_address -offset 0x40000000 -range 0x00001000 [get_bd_addr_segs {/lenet_axi_top_0/S_AXI/reg0}]
validate_bd_design
save_bd_design
make_wrapper -files [get_files design_1.bd] -top -import

# ---------- 6. constraints ----------
set CONSTR "$PRJ/lenet_axi.srcs/constrs_1/new"
file mkdir $CONSTR
set xdc_file [open "$CONSTR/lenet_axi.xdc" w]
puts $xdc_file {## PYNQ-Z2 config voltage for lenet_axi overlay}
puts $xdc_file {set_property CFGBVS VCCO [current_design];}
puts $xdc_file {set_property CONFIG_VOLTAGE 3.3 [current_design];}
close $xdc_file
add_files -fileset constrs_1 -norecurse "$CONSTR/lenet_axi.xdc"
set_property top design_1_wrapper [current_fileset]

# ---------- 7. run synthesis & implementation ----------
set_property strategy Performance_ExtraTimingOpt [get_runs impl_1]
launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    puts "SYNTH FAILED"; exit 1
}
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    puts "IMPL FAILED"; exit 1
}

# ---------- 8. reports ----------
open_run impl_1
report_utilization -hierarchical -file "$PRJ/lenet_utilization.rpt"
report_utilization -file "$PRJ/lenet_utilization_flat.rpt"
report_timing_summary -file "$PRJ/lenet_timing.rpt"
puts "===== LENET IMPL DONE ====="
