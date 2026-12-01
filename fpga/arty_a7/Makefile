CROSS ?= riscv64-unknown-elf
BUILD := build

all: $(BUILD)/arty_a7_top.bit

$(BUILD)/hello.hex:
	$(MAKE) -C ../../sw/hello CROSS=$(CROSS)
	mkdir -p $(BUILD)
	cp ../../sw/hello/hello.hex $@

$(BUILD)/arty_a7_top.bit: $(BUILD)/hello.hex build.tcl
	cd $(BUILD) && vivado -mode batch -source ../build.tcl

clean:
	rm -rf $(BUILD)

.PHONY: all clean
