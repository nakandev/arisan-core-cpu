module rv32i_ahb_top (
    input logic clk,
    input logic rst_n,
    output logic ecall_out,
    input  logic irq_ext,
    input  logic irq_timer,
    input  logic irq_sw,

    // AHB Master Interfaces
    ahb_if.lite_master ahb_i,
    ahb_if.lite_master ahb_d
);

    // CPU - Bridge 間の内部接続ワイヤ
    logic [31:0] imem_addr, imem_rdata;
    logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
    logic        dmem_we, dmem_re;
    logic [3:0]  dmem_be;
    logic [2:0]  dmem_size;
    logic        bus_stall, pipeline_hold;

    // CPUコア インスタンス
    rv32i_3stage_cpu u_cpu (
        .clk        (clk),
        .rst_n      (rst_n),
        .stall      (bus_stall),
        .pipeline_hold (pipeline_hold),
        .imem_addr  (imem_addr),
        .imem_rdata (imem_rdata),
        .dmem_addr  (dmem_addr),
        .dmem_wdata (dmem_wdata),
        .dmem_rdata (dmem_rdata),
        .dmem_we    (dmem_we),
        .dmem_re    (dmem_re),
        .dmem_be    (dmem_be),
        .dmem_size  (dmem_size),
        .ecall_out  (ecall_out),
        .irq_ext    (irq_ext),
        .irq_timer  (irq_timer),
        .irq_sw     (irq_sw)
    );

    // AHB Bridge インスタンス
    rv32i_ahb_bridge u_ahb_bridge (
        .cpu_imem_addr  (imem_addr),
        .cpu_imem_rdata (imem_rdata),
        .cpu_dmem_addr  (dmem_addr),
        .cpu_dmem_wdata (dmem_wdata),
        .cpu_dmem_rdata (dmem_rdata),
        .cpu_dmem_we    (dmem_we),
        .cpu_dmem_re    (dmem_re),
        .cpu_dmem_be    (dmem_be),
        .cpu_dmem_size  (dmem_size),
        .bus_stall      (bus_stall),
        .pipeline_hold  (pipeline_hold),
        // AHB インターフェースの接続
        .ahb_i          (ahb_i),
        .ahb_d          (ahb_d)
    );

endmodule
