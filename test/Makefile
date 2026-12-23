# ==============================================================================
# Makefile for rv32i_ahb_top Verilator & riscv-tests (rv32ui-p-*)
# ==============================================================================

# ツール・パス設定（環境に合わせて変更）
export PATH := $(HOME)/nakan/work/study/riscv/gcc/build32/bin:$(PATH)
VERILATOR        ?= verilator
CROSS            ?= riscv32-unknown-elf
RISCV_TESTS_DIR  ?= $(CURDIR)/riscv-tests
BUILD_DIR        ?= $(CURDIR)/build
BIN_DIR          ?= $(BUILD_DIR)/rv32ui_bin
LOG_DIR          ?= $(BUILD_DIR)/logs
SIM_BIN          ?= $(BUILD_DIR)/obj_dir/Vtb_rv32i_top

# VERILATOR_W_FLAGS = -Wall
VERILATOR_W_FLAGS += -Wno-DECLFILENAME -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC

MAX_CYCLES       ?= 200000
TEST_GLOB        ?= rv32ui-p-*
JOBS             ?= $(shell nproc 2>/dev/null || echo 4)

# RTL / TB ソース一覧
SV_SRCS := \
	$(CURDIR)/../rtl/interface/ahb_if.sv \
	$(CURDIR)/../rtl/core/rv32i_csr.sv \
	$(CURDIR)/../rtl/core/rv32i_3stage_cpu.sv \
	$(CURDIR)/../rtl/ahbif/rv32i_ahb_bridge.sv \
	$(CURDIR)/../rtl/ahbif/rv32i_ahb_top.sv \
	$(CURDIR)/../tb/ahb_sram.sv \
	$(CURDIR)/../tb/tb_rv32i_top.sv

CPP_SRCS := $(CURDIR)/../tb/sim_main.cpp

# 0x00000000 配置用リンカスクリプト
LINK_LD           := $(RISCV_TESTS_DIR)/env/p/link.ld
LINK_PATCH_STAMP  := $(BUILD_DIR)/.link_ld_0x0.done

# M-mode トラップ/CSR テスト (一部は U/S モードや PMP 等が必要なため対象外)
test-rv32mi:
	$(MAKE) test-rv32ui TEST_GLOB='rv32mi-p-*'

# rv32um-p-* は MUL/DIV/REM を含む標準M拡張テスト
test-rv32m:
	$(MAKE) test-rv32ui TEST_GLOB='rv32um-p-*'

.PHONY: all sim patch-link-ld riscv-tests-build bins test-rv32ui test-rv32mi test-rv32m test-divider soc-hex soc-sim clean distclean

all: test-rv32ui

# 1. Verilator テストベンチのビルド
sim: $(SIM_BIN)

test-divider:
	$(VERILATOR) --binary --timing --Mdir $(BUILD_DIR)/divider \
		--top-module tb_divider $(VERILATOR_W_FLAGS) \
		$(CURDIR)/../rtl/core/rv32i_csr.sv \
		$(CURDIR)/../rtl/core/rv32i_3stage_cpu.sv \
		$(CURDIR)/../tb/tb_divider.sv
	$(BUILD_DIR)/divider/Vtb_divider

$(SIM_BIN): $(SV_SRCS) $(CPP_SRCS)
	@mkdir -p $(BUILD_DIR)
	$(VERILATOR) --cc --exe --build --trace --timing \
		--Mdir $(BUILD_DIR)/obj_dir \
		--top-module tb_rv32i_top \
		$(VERILATOR_W_FLAGS) \
		$(SV_SRCS) $(CPP_SRCS)

# 2. riscv-tests のビルド（RV32UI ターゲット）
riscv-tests-build: patch-link-ld
	@if [ ! -d "$(RISCV_TESTS_DIR)" ]; then \
		echo "[ERROR] RISCV_TESTS_DIR not found: $(RISCV_TESTS_DIR)"; \
		echo "Run: git clone --recursive https://github.com/riscv-software-src/riscv-tests.git $(RISCV_TESTS_DIR)"; \
		exit 1; \
	fi
	@if [ ! -f "$(RISCV_TESTS_DIR)/configure" ]; then \
		(cd $(RISCV_TESTS_DIR) && autoconf); \
	fi
	@if [ ! -f "$(RISCV_TESTS_DIR)/Makefile" ]; then \
		(cd $(RISCV_TESTS_DIR) && ./configure --with-xlen=32 --target=$(CROSS)); \
	fi
	$(MAKE) -C $(RISCV_TESTS_DIR) -j$(JOBS) isa

# env/p/link.ld の 0x80000000 を 0x00000000 に書き換える（未適用時のみ実行）
patch-link-ld: $(LINK_PATCH_STAMP)

$(LINK_PATCH_STAMP): $(LINK_LD) | $(BUILD_DIR)
	@if grep -q "0x80000000" "$(LINK_LD)"; then \
		sed -i.bak 's/0x80000000/0x00000000/g' "$(LINK_LD)"; \
		echo "[INFO] Patched $(LINK_LD): 0x80000000 -> 0x00000000 (backup: $(LINK_LD).bak)"; \
	else \
		echo "[INFO] $(LINK_LD) already uses 0x00000000"; \
	fi
	@touch "$@"

# 3. rv32ui-p-* ELF を 0x00000000 再配置して .bin 化
bins: riscv-tests-build
	@mkdir -p $(BIN_DIR)
	@count=0; \
	for elf in $(RISCV_TESTS_DIR)/isa/rv32ui-p-* $(RISCV_TESTS_DIR)/isa/rv32mi-p-* $(RISCV_TESTS_DIR)/isa/rv32um-p-*; do \
		case "$$elf" in *.dump) continue ;; esac; \
		[ -f "$$elf" ] || continue; \
		name=$$(basename "$$elf"); \
		out_bin="$(BIN_DIR)/$${name}.bin"; \
		$(CROSS)-objcopy -O binary "$$elf" "$$out_bin"; \
		count=$$((count + 1)); \
	done; \
	echo "[INFO] Generated $$count binaries in $(BIN_DIR)"

# 4. 全 rv32ui-p-*.bin を Verilator で順次実行し集計
test-rv32ui: sim bins
	@mkdir -p $(LOG_DIR)
	@pass=0; fail=0; total=0; failed_list=""; \
	for bin in $(BIN_DIR)/$(TEST_GLOB).bin; do \
		[ -f "$$bin" ] || continue; \
		total=$$((total + 1)); \
		name=$$(basename "$$bin" .bin); \
		log_file="$(LOG_DIR)/$${name}.log"; \
		tohost=$$($(CROSS)-nm "$(RISCV_TESTS_DIR)/isa/$$name" | awk '$$3 == "tohost" {print "0x" $$1}'); \
		if $(SIM_BIN) --bin "$$bin" --max-cycles $(MAX_CYCLES) $${tohost:+--tohost $$tohost} > "$$log_file" 2>&1; then \
			pass=$$((pass + 1)); \
			printf "PASS  %-24s %s\n" "$$name" "$$(cat "$$log_file")"; \
		else \
			fail=$$((fail + 1)); \
			failed_list="$$failed_list $$name"; \
			printf "FAIL  %-24s %s\n" "$$name" "$$(cat "$$log_file")"; \
		fi; \
	done; \
	echo "=========================================="; \
	echo "TOTAL=$$total  PASS=$$pass  FAIL=$$fail"; \
	if [ -n "$$failed_list" ]; then \
		echo "FAILED TESTS:$$failed_list"; \
		exit 1; \
	fi

# 5. SoC (CPU + RAM + UART) のシステムテスト: sw/hello を実行し UART 出力を検証
SOC_BUILD_DIR := $(BUILD_DIR)/soc
SOC_HEX       := $(CURDIR)/../sw/hello/hello.hex
SOC_SRCS := \
	$(CURDIR)/../rtl/interface/ahb_if.sv \
	$(CURDIR)/../rtl/core/rv32i_csr.sv \
	$(CURDIR)/../rtl/core/rv32i_3stage_cpu.sv \
	$(CURDIR)/../rtl/ahbif/rv32i_ahb_bridge.sv \
	$(CURDIR)/../rtl/ahbif/rv32i_ahb_top.sv \
	$(CURDIR)/../rtl/mem/ahb_dpram.sv \
	$(CURDIR)/../rtl/soc/ahb_dmem_decoder.sv \
	$(CURDIR)/../rtl/uart/uart_fifo.sv \
	$(CURDIR)/../rtl/uart/uart_tx.sv \
	$(CURDIR)/../rtl/uart/uart_rx.sv \
	$(CURDIR)/../rtl/uart/ahblite_uart.sv \
	$(CURDIR)/../rtl/soc/rv32i_soc.sv \
	$(CURDIR)/../tb/tb_rv32i_soc.sv

soc-hex:
	$(MAKE) -C $(CURDIR)/../sw/hello CROSS=$(CROSS)

soc-sim: soc-hex
	$(VERILATOR) --binary --timing --Mdir $(SOC_BUILD_DIR) \
		--top-module tb_rv32i_soc \
		-GINIT_FILE='"$(SOC_HEX)"' \
		$(VERILATOR_W_FLAGS) -Wno-fatal -Wno-TIMESCALEMOD \
		$(SOC_SRCS)
	$(SOC_BUILD_DIR)/Vtb_rv32i_soc

clean:
	rm -rf $(BUILD_DIR)

distclean: clean
	rm -rf $(RISCV_TESTS_DIR)
