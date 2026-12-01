// =============================================================================
// File Name   : sim_main.cpp
// Description : Verilator C++ testbench driver for rv32i_ahb_top
// =============================================================================

#include "Vtb_rv32i_top.h"
#include "Vtb_rv32i_top__Dpi.h"
#include "verilated.h"
#include "verilated_vcd_c.h"
#include "svdpi.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <cstring>
#include <string>
#include <vector>

namespace {

// 符号拡張ヘルパ（bit [msb:0] を 32bit 符号付き整数へ拡張）
static inline int32_t sext32(uint32_t val, int msb) {
    uint32_t shift = 31u - static_cast<uint32_t>(msb);
    return static_cast<int32_t>(val << shift) >> shift;
}

// RV32I 命令ワードから opcode / rd / rs1 / rs2 / imm を抽出して表示
static void dump_ex_inst(uint64_t cycle, uint32_t pc, uint32_t inst, uint32_t rd_idx, uint32_t rd_val) {
    uint32_t opcode = inst & 0x7Fu;
    uint32_t rd     = (inst >> 7) & 0x1Fu;
    uint32_t funct3 = (inst >> 12) & 0x7u;
    uint32_t rs1    = (inst >> 15) & 0x1Fu;
    uint32_t rs2    = (inst >> 20) & 0x1Fu;

    int32_t imm = 0;
    const char* fmt = "R/SYS";

    switch (opcode) {
        case 0x13: // OP-IMM (addi, slti, xori, ori, andi, slli, srli, srai)
        case 0x03: // LOAD (lb, lh, lw, lbu, lhu)
        case 0x67: // JALR
            fmt = "I";
            imm = sext32((inst >> 20) & 0xFFFu, 11);
            break;

        case 0x23: { // STORE (sb, sh, sw)
            fmt = "S";
            uint32_t imm_s = ((inst >> 7) & 0x1Fu) | (((inst >> 25) & 0x7Fu) << 5);
            imm = sext32(imm_s, 11);
            break;
        }

        case 0x63: { // BRANCH (beq, bne, blt, bge, bltu, bgeu)
            fmt = "B";
            uint32_t imm_b = (((inst >> 8) & 0xFu) << 1) |
                           (((inst >> 25) & 0x3Fu) << 5) |
                           (((inst >> 7) & 0x1u) << 11) |
                           (((inst >> 31) & 0x1u) << 12);
            imm = sext32(imm_b, 12);
            break;
        }

        case 0x37: // LUI
        case 0x17: // AUIPC
            fmt = "U";
            imm = static_cast<int32_t>(inst & 0xFFFFF000u);
            break;

        case 0x6F: { // JAL
            fmt = "J";
            uint32_t imm_j = (((inst >> 21) & 0x3FFu) << 1) |
                           (((inst >> 20) & 0x1u) << 11) |
                           (((inst >> 12) & 0xFFu) << 12) |
                           (((inst >> 31) & 0x1u) << 20);
            imm = sext32(imm_j, 20);
            break;
        }

        default: // OP (0x33), SYSTEM/ECALL (0x73), FENCE (0x0F) など
            fmt = "R/O";
            imm = 0;
            break;
    }

    std::printf(
        "[DBG cyc=%llu] pc=0x%08x inst=0x%08x (%-5s) "
        "opcode=0x%02x rd=x%-2u rs1=x%-2u rs2=x%-2u funct3=0x%x imm=%d (0x%08x)"
        // " rdval[%2d]=(0x%08x)"
        "\n"
        ,
        static_cast<unsigned long long>(cycle),
        pc,
        inst,
        fmt,
        opcode,
        rd,
        rs1,
        rs2,
        funct3,
        imm,
        static_cast<uint32_t>(imm)
        // ,rd_idx
        // ,rd_val
    );
}

bool load_binary(const std::string& path, uint32_t load_offset, size_t mem_bytes) {
    std::ifstream ifs(path, std::ios::binary | std::ios::ate);
    if (!ifs) {
        std::fprintf(stderr, "[ERROR] Failed to open binary: %s\n", path.c_str());
        return false;
    }

    const std::streamsize size = ifs.tellg();
    if (size <= 0) {
        std::fprintf(stderr, "[ERROR] Empty binary: %s\n", path.c_str());
        return false;
    }

    ifs.seekg(0, std::ios::beg);
    std::vector<char> buf(static_cast<size_t>(size));
    if (!ifs.read(buf.data(), size)) {
        std::fprintf(stderr, "[ERROR] Failed to read binary: %s\n", path.c_str());
        return false;
    }

    if (static_cast<size_t>(load_offset) + buf.size() > mem_bytes) {
        std::fprintf(stderr, "[ERROR] Binary size (%zu) exceeds SRAM capacity (%zu)\n",
                     buf.size(), mem_bytes);
        return false;
    }

    dpi_clear_mem();
    for (size_t i = 0; i < buf.size(); ++i) {
        dpi_write_byte(static_cast<int>(load_offset + i),
                       static_cast<uint8_t>(buf[i]));
    }
    return true;
}

} // namespace

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);

    std::string bin_path;
    std::string vcd_path = "dump.vcd";
    uint64_t max_cycles  = 100000;
    bool enable_vcd      = false;
    bool debug_mode = false;
    bool use_tohost = false;
    uint32_t tohost_addr = 0;

    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (arg == "--bin" && i + 1 < argc) {
            bin_path = argv[++i];
        } else if (arg == "--max-cycles" && i + 1 < argc) {
            max_cycles = std::strtoull(argv[++i], nullptr, 10);
        } else if (arg == "--vcd") {
            enable_vcd = true;
            if (i + 1 < argc && argv[i + 1][0] != '-') {
                vcd_path = argv[++i];
            }
        }
        else if (arg == "--tohost" && i + 1 < argc) {
            use_tohost = true;
            tohost_addr = static_cast<uint32_t>(std::strtoul(argv[++i], nullptr, 0));
        }
        else if (arg == "-d" || arg == "--debug") {
            debug_mode = true;
        }
    }

    if (bin_path.empty()) {
        std::fprintf(stderr, "Usage: %s --bin <program.bin> [--max-cycles N] [--vcd [file.vcd]]\n",
                     argv[0]);
        return 2;
    }

    constexpr size_t MEM_BYTES = 65536;

    auto top = std::make_unique<Vtb_rv32i_top>();
    svSetScope(svGetScopeFromName("TOP.tb_rv32i_top"));

    if (!load_binary(bin_path, 0x00000000u, MEM_BYTES)) {
        return 2;
    }

    VerilatedVcdC* tfp = nullptr;
    if (enable_vcd) {
        Verilated::traceEverOn(true);
        tfp = new VerilatedVcdC;
        top->trace(tfp, 99);
        tfp->open(vcd_path.c_str());
    }

    uint64_t sim_time = 0;
    auto tick = [&](int clk_val) {
        top->clk = clk_val;
        top->eval();
        if (tfp) {
            tfp->dump(sim_time);
        }
        sim_time += 5; // 100MHz相当 (半周期 5ns)
    };

    // リセットシーケンス
    top->rst_n = 0;
    for (int i = 0; i < 4; ++i) {
        tick(0);
        tick(1);
    }
    top->rst_n = 1;

    bool finished = false;
    bool passed   = false;
    uint32_t gp_val = 0;
    uint64_t cycle = 0;

    for (; cycle < max_cycles; ++cycle) {
        tick(0);

        // tohost へのストアで終了判定 (1: PASS, それ以外: (test#<<1)|1)
        if (use_tohost && top->st_valid && top->st_addr == tohost_addr) {
            gp_val = top->st_data;
            finished = true;
            passed = (gp_val == 1u);
            break;
        }

        tick(1);

        if (debug_mode) {
          if (top->rst_n == 1) {
              dump_ex_inst(cycle, top->pc_ex_out, top->inst_ex_out, top->rd, top->rd_out);
          }
        }

        // ecall 検出時に合否を判定（riscv-tests規約: gp(x3) == 1 で PASS）
        if (!use_tohost && top->ecall_out) {
            // 直前命令 (addi x3, x0, 1) の WB 書き込み完了を1サイクル待つ
            tick(0);
            tick(1);
            gp_val = top->gp_reg_out;
            finished = true;
            passed = (gp_val == 1u);
            break;
        }
    }

    // 終了直後の数サイクルをダンプに残す
    for (int i = 0; i < 3; ++i) {
        tick(0);
        tick(1);
    }

    if (tfp) {
        tfp->close();
        delete tfp;
    }
    top->final();

    if (!finished) {
        std::printf("[TIMEOUT] %s (cycles=%llu, pc=0x%08x, gp=%u)\n",
                    bin_path.c_str(),
                    static_cast<unsigned long long>(cycle),
                    top->pc_ex_out,
                    gp_val);
        return 1;
    }

    if (passed) {
        std::printf("[PASS] %s (cycles=%llu, gp=%u)\n",
                    bin_path.c_str(),
                    static_cast<unsigned long long>(cycle),
                    gp_val);
        return 0;
    } else {
        std::printf("[FAIL] %s (cycles=%llu, gp=%u / test#%u failed, pc=0x%08x)\n",
                    bin_path.c_str(),
                    static_cast<unsigned long long>(cycle),
                    gp_val,
                    gp_val >> 1,
                    top->pc_ex_out);
        return 1;
    }
}
