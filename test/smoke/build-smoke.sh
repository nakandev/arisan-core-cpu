#!/bin/bash

cmd=(verilator
  --cc --exe --build --trace --timing
  --top-module tb_rv32i_top
  # -Wall -Wno-DECLFILENAME -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC
  ../../../interface/ahb/ahb_if.sv ../rtl/core/rv32i_3stage_cpu.sv ../rtl/ahbif/rv32i_ahb_bridge.sv ../rtl/ahbif/rv32i_ahb_top.sv ../tb/ahb_sram.sv ../tb/tb_rv32i_top.sv
  ../tb/sim_main.cpp
)
"${cmd[@]}"

riscv32-unknown-elf-gcc -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles \
  -Ttext=0x00000000 smoke.S -o smoke.elf
riscv32-unknown-elf-objcopy -O binary smoke.elf smoke.bin
riscv32-unknown-elf-objdump -d smoke.elf -M no-aliases,numeric > smoke.dis

# バイナリ指定で実行（VCD出力あり）
./obj_dir/Vtb_rv32i_top --bin smoke.bin --vcd smoke.vcd
