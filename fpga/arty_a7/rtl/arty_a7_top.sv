// Arty A7-100T トップ: 100MHz -> MMCM -> 30MHz で rv32i_soc を動かす
module arty_a7_top #(
    parameter string INIT_FILE = "hello.hex"
) (
    input  logic       CLK100MHZ,
    input  logic       ck_rst,        // active low
    input  logic       uart_txd_in,   // PC -> FPGA
    output logic       uart_rxd_out,  // FPGA -> PC
    output logic [3:0] led
);

    logic clkfb, clkfb_buf, clk30_unbuf, clk30, locked;

    MMCME2_BASE #(
        .CLKIN1_PERIOD    (10.0),
        .CLKFBOUT_MULT_F  (9.0),   // VCO = 900MHz
        .DIVCLK_DIVIDE    (1),
        .CLKOUT0_DIVIDE_F (30.0)   // 30MHz
    ) u_mmcm (
        .CLKIN1   (CLK100MHZ),
        .CLKFBIN  (clkfb_buf),
        .CLKFBOUT (clkfb),
        .CLKOUT0  (clk30_unbuf),
        .LOCKED   (locked),
        .PWRDWN   (1'b0),
        .RST      (1'b0)
    );

    BUFG u_bufg_fb  (.I(clkfb),        .O(clkfb_buf));
    BUFG u_bufg_clk (.I(clk30_unbuf),  .O(clk30));

    // 非同期アサート / 同期ディアサートのリセット
    (* ASYNC_REG = "TRUE" *) logic [2:0] rst_sync;
    wire rst_async_n = ck_rst & locked;

    always_ff @(posedge clk30 or negedge rst_async_n) begin
        if (!rst_async_n) rst_sync <= 3'b000;
        else              rst_sync <= {rst_sync[1:0], 1'b1};
    end
    wire rst_n = rst_sync[2];

    logic ecall_out;
    logic [3:0] dbg;

    rv32i_soc #(
        .CLK_HZ    (30_000_000),
        .BAUD      (115200),
        .MEM_BYTES (65536),
        .INIT_FILE (INIT_FILE)
    ) u_soc (
        .clk       (clk30),
        .rst_n     (rst_n),
        .uart_rxd  (uart_txd_in),
        .uart_txd  (uart_rxd_out),
        .ecall_out (ecall_out),
        .dbg       (dbg)
    );

    // 一時デバッグ: LD4=if_ex_valid, LD5=CSR命令デコード, LD6=CSR書込, LD7=トラップ
    assign led = dbg;

endmodule
