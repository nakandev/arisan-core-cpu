# 使い方: build ディレクトリ内で hello.hex を置いて
#   vivado -mode batch -source ../build.tcl
set root [file normalize [file join [file dirname [info script]] ../..]]
set part xc7a100tcsg324-1

set srcs [list \
    $root/rtl/interface/ahb_if.sv \
    $root/rtl/core/rv32i_csr.sv \
    $root/rtl/core/rv32i_3stage_cpu.sv \
    $root/rtl/ahbif/rv32i_ahb_bridge.sv \
    $root/rtl/ahbif/rv32i_ahb_top.sv \
    $root/rtl/mem/ahb_dpram.sv \
    $root/rtl/soc/ahb_dmem_decoder.sv \
    $root/rtl/uart/uart_fifo.sv \
    $root/rtl/uart/uart_tx.sv \
    $root/rtl/uart/uart_rx.sv \
    $root/rtl/uart/ahblite_uart.sv \
    $root/rtl/soc/rv32i_soc.sv \
    $root/fpga/arty_a7/rtl/arty_a7_top.sv]

read_verilog -sv $srcs
read_xdc $root/fpga/arty_a7/constraints/arty_a7.xdc

synth_design -top arty_a7_top -part $part \
    -generic INIT_FILE=[file normalize hello.hex]
opt_design
place_design
route_design
report_timing_summary -file timing.rpt
report_utilization -file util.rpt
write_bitstream -force arty_a7_top.bit
