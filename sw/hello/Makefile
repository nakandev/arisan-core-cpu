CROSS   ?= riscv64-unknown-elf
MAIN    ?= main.c
CFLAGS  := -march=rv32i_zicsr -mabi=ilp32 -O2 -Wall -ffreestanding -nostdlib -nostartfiles -static -mno-relax -Wl,--build-id=none

all: hello.hex

hello.elf: crt0.S $(MAIN) uart.c uart.h csr.h link.ld
	$(CROSS)-gcc $(CFLAGS) -T link.ld -o $@ crt0.S $(MAIN) uart.c

hello.bin: hello.elf
	$(CROSS)-objcopy -O binary $< $@

# 32bit リトルエンディアンワード単位の $readmemh 用ファイル
hello.hex: hello.bin
	od -An -v -tx4 -w4 $< | tr -d ' ' > $@

dump: hello.elf
	$(CROSS)-objdump -d $<

clean:
	rm -f hello.elf hello.bin hello.hex

.PHONY: all dump clean
