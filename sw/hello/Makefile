CROSS   ?= riscv64-unknown-elf
CFLAGS  := -march=rv32i_zicsr -mabi=ilp32 -O2 -Wall -ffreestanding -nostdlib -nostartfiles -static -mno-relax

all: hello.hex

hello.elf: crt0.S main.c uart.c uart.h csr.h link.ld
	$(CROSS)-gcc $(CFLAGS) -T link.ld -o $@ crt0.S main.c uart.c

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
