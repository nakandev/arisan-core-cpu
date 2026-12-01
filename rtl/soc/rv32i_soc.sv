// =============================================================================
// rv32i_soc : CPU + デュアルポート RAM + データバスデコーダ + UART
//   メモリマップ
//     0x0000_0000 : RAM (MEM_BYTES)
//     0x1000_0000 : UART (ahblite_uart のレジスタ)
// =============================================================================
module rv32i_soc #(
    parameter int    CLK_HZ    = 30_000_000,
    parameter int    BAUD      = 115200,
    parameter int    MEM_BYTES = 65536,
    parameter string INIT_FILE = ""
) (
    input  logic clk,
    input  logic rst_n,
    input  logic uart_rxd,
    output logic uart_txd,
    output logic ecall_out,
    output logic [3:0] dbg
);

    logic uart_hresp;
    logic uart_irq;

    ahb_if #(.AW(32), .DW(32)) if_i    (.HCLK(clk), .HRESETn(rst_n)); // CPU 命令バス
    ahb_if #(.AW(32), .DW(32)) if_d    (.HCLK(clk), .HRESETn(rst_n)); // CPU データバス
    ahb_if #(.AW(32), .DW(32)) if_ram  (.HCLK(clk), .HRESETn(rst_n)); // RAM データポート
    ahb_if #(.AW(32), .DW(32)) if_uart (.HCLK(clk), .HRESETn(rst_n)); // UART

    // 命令バスは単一スレーブ (RAM ポート a) のため HREADY を直結
    assign if_i.HREADY = if_i.HREADYOUT;

    rv32i_ahb_top u_cpu (
        .clk       (clk),
        .rst_n     (rst_n),
        .ecall_out (ecall_out),
        .dbg       (dbg),
        .irq_ext   (uart_irq),
        .irq_timer (1'b0),
        .irq_sw    (1'b0),
        .ahb_i     (if_i.lite_master),
        .ahb_d     (if_d.lite_master)
    );

    ahb_dpram #(
        .MEM_BYTES (MEM_BYTES),
        .INIT_FILE (INIT_FILE)
    ) u_ram (
        .a (if_i.lite_slave),
        .b (if_ram.lite_slave)
    );

    ahb_dmem_decoder u_dec (
        .s      (if_d),
        .m_ram  (if_ram),
        .m_uart (if_uart)
    );


    ahblite_uart #(
        .CLK_HZ (CLK_HZ),
        .BAUD   (BAUD)
    ) u_uart (
        .HCLK      (clk),
        .HRESETn   (rst_n),
        .HADDR     (if_uart.HADDR),
        .HTRANS    (if_uart.HTRANS),
        .HWRITE    (if_uart.HWRITE),
        .HWDATA    (if_uart.HWDATA),
        .HREADY    (if_uart.HREADY),
        .HRDATA    (if_uart.HRDATA),
        .HREADYOUT (if_uart.HREADYOUT),
        .HRESP     (uart_hresp),
        .uart_rxd  (uart_rxd),
        .uart_txd  (uart_txd),
        .uart_irq  (uart_irq)
    );

    assign if_uart.HRESP = {1'b0, uart_hresp};

endmodule
