CROSS ?= riscv64-unknown-elf
BUILD := build

all: $(BUILD)/arty_a7_top.bit

$(BUILD)/hello.hex:
	$(MAKE) -C ../../sw/hello CROSS=$(CROSS)
	mkdir -p $(BUILD)
	cp ../../sw/hello/hello.hex $@

$(BUILD)/arty_a7_top.bit: $(BUILD)/hello.hex build.tcl
	cd $(BUILD) && vivado -mode batch -source ../build.tcl

program: $(BUILD)/arty_a7_top.bit
	vivado -mode batch -source program.tcl -tclargs $<

# ArtyのUSB-UARTは通常2つ目のttyUSB。必要なら make term TTY=/dev/ttyUSBn
TTY  ?= /dev/ttyUSB1
BAUD ?= 115200

term:
	screen $(TTY) $(BAUD)

clean:
	rm -rf $(BUILD)

.PHONY: all program term clean
