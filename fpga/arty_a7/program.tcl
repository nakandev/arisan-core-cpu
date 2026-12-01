# 使い方: fpga/arty_a7 で
#   vivado -mode batch -source program.tcl [-tclargs <bitfile>]
# bitfile 省略時は build/arty_a7_top.bit
if {$argc > 0} {
    set bit [file normalize [lindex $argv 0]]
} else {
    set bit [file normalize [file join [file dirname [info script]] build arty_a7_top.bit]]
}
if {![file exists $bit]} {
    puts "ERROR: bitstream not found: $bit"
    exit 1
}

open_hw_manager
connect_hw_server
open_hw_target

set dev [lindex [get_hw_devices xc7a100t_0] 0]
if {$dev eq ""} {
    puts "ERROR: xc7a100t not found on JTAG chain"
    exit 1
}
current_hw_device $dev
set_property PROGRAM.FILE $bit $dev
program_hw_devices $dev
refresh_hw_device $dev

puts "Programmed: $bit"
close_hw_target
disconnect_hw_server
close_hw_manager
