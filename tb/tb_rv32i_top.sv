// =============================================================================
// File Name   : tb_rv32i_top.sv
// Description : Top testbench wrapper for rv32i_ahb_top with Verilator
// =============================================================================

module tb_rv32i_top #(
    parameter int MEM_BYTES = 65536,
    parameter int RAND_WAIT = 0
) (
    input  logic        clk,
    input  logic        rst_n,
    output logic        ecall_out,
    output logic [31:0] rd,
    output logic [31:0] rd_out,
    output logic [31:0] gp_reg_out,
    output logic [31:0] pc_ex_out,
    output logic [31:0] inst_ex_out,
    output logic        st_valid,
    output logic [31:0] st_addr,
    output logic [31:0] st_data
);

    // AHB-Lite インターフェースインスタンス
    ahb_if #(.AW(32), .DW(32)) if_imem (.HCLK(clk), .HRESETn(rst_n));
    ahb_if #(.AW(32), .DW(32)) if_dmem (.HCLK(clk), .HRESETn(rst_n));

    // AHB-Lite では HREADY はスレーブの HREADYOUT をマスタ/スレーブ双方へ戻す
    logic imem_hready_out;
    logic dmem_hready_out;

    assign if_imem.HREADY = imem_hready_out;
    assign if_dmem.HREADY = dmem_hready_out;

    // DUT
    rv32i_ahb_top u_dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .ecall_out (ecall_out),
        .dbg       (),
        .irq_ext   (1'b0),
        .irq_timer (1'b0),
        .irq_sw    (1'b0),
        .ahb_i     (if_imem.lite_master),
        .ahb_d     (if_dmem.lite_master)
    );

    // 命令メモリ用 SRAM（読み出し中心・書き込み同期用）
    ahb_sram #(
        .MEM_BYTES   (MEM_BYTES),
        .BASE_ADDR   (32'h0000_0000),
        .RAND_WAIT   (RAND_WAIT),
        .WAIT_PROB_N (4),
        .ALLOW_WRITE (0)
    ) u_imem_sram (
        .bus (if_imem.lite_slave)
    );

    // データメモリ用 SRAM
    ahb_sram #(
        .MEM_BYTES   (MEM_BYTES),
        .BASE_ADDR   (32'h0000_0000),
        .RAND_WAIT   (RAND_WAIT),
        .WAIT_PROB_N (4)
    ) u_dmem_sram (
        .bus (if_dmem.lite_slave)
    );

    // imem_sram の HREADYOUT を外部へ取り出し
    always_comb begin
        imem_hready_out = if_imem.HREADYOUT;
        dmem_hready_out = if_dmem.HREADYOUT;
    end

    // データSRAMへのストアを命令SRAM側にも反映（自己書き換え・データ領域共有対応）
    always_ff @(posedge clk) begin
        if (rst_n && u_dmem_sram.dp_active && u_dmem_sram.dp_write && if_dmem.HREADY) begin
            int off;
            off = int'(u_dmem_sram.dp_addr - 32'h0000_0000);
            if (off >= 0 && off < MEM_BYTES) begin
                case (u_dmem_sram.dp_size)
                    3'b000: begin
                        u_imem_sram.mem[off] <= if_dmem.HWDATA[8*u_dmem_sram.dp_addr[1:0] +: 8];
                    end
                    3'b001: begin
                        if (off + 1 < MEM_BYTES) begin
                            u_imem_sram.mem[off + 0] <= if_dmem.HWDATA[16*u_dmem_sram.dp_addr[1] +: 8];
                            u_imem_sram.mem[off + 1] <= if_dmem.HWDATA[16*u_dmem_sram.dp_addr[1] + 8 +: 8];
                        end
                    end
                    3'b010: begin
                        if (off + 3 < MEM_BYTES) begin
                            u_imem_sram.mem[off + 0] <= if_dmem.HWDATA[7:0];
                            u_imem_sram.mem[off + 1] <= if_dmem.HWDATA[15:8];
                            u_imem_sram.mem[off + 2] <= if_dmem.HWDATA[23:16];
                            u_imem_sram.mem[off + 3] <= if_dmem.HWDATA[31:24];
                        end
                    end
                    default: begin
                        if (off + 3 < MEM_BYTES) begin
                            u_imem_sram.mem[off + 0] <= if_dmem.HWDATA[7:0];
                            u_imem_sram.mem[off + 1] <= if_dmem.HWDATA[15:8];
                            u_imem_sram.mem[off + 2] <= if_dmem.HWDATA[23:16];
                            u_imem_sram.mem[off + 3] <= if_dmem.HWDATA[31:24];
                        end
                    end
                endcase
            end
        end
    end

    // デバッグ・合否判定用の内部信号観測
    assign rd          = u_dut.u_cpu.rd_addr;
    assign rd_out      = u_dut.u_cpu.rf[u_dut.u_cpu.rd_addr];
    assign gp_reg_out  = u_dut.u_cpu.rf[3];     // x3 (gp): riscv-tests のテスト番号/合否
    assign pc_ex_out   = u_dut.u_cpu.if_ex.pc;
    assign inst_ex_out = u_dut.u_cpu.if_ex.inst;

    // CPU が発行するストア (tohost 監視用)
    assign st_valid = u_dut.u_cpu.dmem_we && !u_dut.u_cpu.stall;
    assign st_addr  = u_dut.u_cpu.dmem_addr;
    assign st_data  = u_dut.u_cpu.dmem_wdata;

    // バイナリロード用タスク（C++からDPIまたは階層経由で呼び出し可能）
    export "DPI-C" function dpi_clear_mem;
    export "DPI-C" function dpi_write_byte;

    function void dpi_clear_mem();
        for (int i = 0; i < MEM_BYTES; i++) begin
            u_imem_sram.mem[i] = 8'h00;
            u_dmem_sram.mem[i] = 8'h00;
        end
    endfunction

    function void dpi_write_byte(input int addr, input byte data);
        if (addr >= 0 && addr < MEM_BYTES) begin
            u_imem_sram.mem[addr] = data;
            u_dmem_sram.mem[addr] = data;
        end
    endfunction

endmodule
