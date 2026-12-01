// =============================================================================
// AHB-Lite UART スレーブ (8N1, TX/RX FIFO 付き)
//
// レジスタマップ (32bit アクセス / バイトアクセス可、ワード境界に配置)
//   0x00 TXDATA   W   [7:0] 送信データ (FIFO が full のときは破棄)
//   0x04 RXDATA   R   [7:0] 受信データ (読み出しで FIFO から取り出し)
//   0x08 STATUS   R   [0] TX_FULL   [1] TX_IDLE (FIFO 空かつ送信完了)
//                     [2] RX_VALID  [3] RX_FULL
//                     [4] RX_OVERRUN    (W1C)
//                     [5] RX_FRAME_ERR  (W1C)
//   0x0C CTRL     RW  [0] TX_IRQ_EN (TX FIFO 空で割り込み)
//                     [1] RX_IRQ_EN (RX_VALID で割り込み)
//   0x10 BAUDDIV  RW  [15:0] 1ビット期間 = BAUDDIV + 1 クロック
//                     リセット値 = CLK_HZ / BAUD - 1
// =============================================================================
module ahblite_uart #(
    parameter int CLK_HZ   = 30_000_000,
    parameter int BAUD     = 115200,
    parameter int TX_DEPTH = 16,
    parameter int RX_DEPTH = 16
) (
    // AHB-Lite インタフェース
    input  logic        HCLK,
    input  logic        HRESETn,
    input  logic [31:0] HADDR,
    input  logic [1:0]  HTRANS,
    input  logic        HWRITE,
    input  logic [31:0] HWDATA,
    input  logic        HREADY,     // バス全体の転送完了信号
    output logic [31:0] HRDATA,
    output logic        HREADYOUT,
    output logic        HRESP,

    // UART ピン
    input  logic        uart_rxd,
    output logic        uart_txd,

    output logic        uart_irq
);

    localparam [1:0]  TRN_NONSEQ = 2'b10;
    localparam [1:0]  TRN_SEQ    = 2'b11;
    localparam [15:0] BAUDDIV_RESET = 16'((CLK_HZ + BAUD / 2) / BAUD - 1);

    // AHB アドレスフェーズ
    logic        write_phase, read_phase;
    logic [4:0]  addr_phase;

    always_ff @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            write_phase <= 1'b0;
            read_phase  <= 1'b0;
            addr_phase  <= 5'd0;
        end else if (HREADY) begin
            if (HTRANS == TRN_NONSEQ || HTRANS == TRN_SEQ) begin
                addr_phase  <= HADDR[4:0];
                write_phase <= HWRITE;
                read_phase  <= ~HWRITE;
            end else begin
                write_phase <= 1'b0;
                read_phase  <= 1'b0;
            end
        end
    end

    wire wr_txdata  = write_phase && (addr_phase == 5'h00);
    wire rd_rxdata  = read_phase  && (addr_phase == 5'h04);
    wire wr_status  = write_phase && (addr_phase == 5'h08);
    wire wr_ctrl    = write_phase && (addr_phase == 5'h0C);
    wire wr_bauddiv = write_phase && (addr_phase == 5'h10);

    // レジスタ
    logic [1:0]  reg_ctrl;
    logic [15:0] reg_bauddiv;
    logic        reg_overrun, reg_frame_err;

    always_ff @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            reg_ctrl    <= 2'b00;
            reg_bauddiv <= BAUDDIV_RESET;
        end else begin
            if (wr_ctrl)    reg_ctrl    <= HWDATA[1:0];
            if (wr_bauddiv) reg_bauddiv <= HWDATA[15:0];
        end
    end

    // TX 経路
    logic       txf_empty, txf_full, tx_busy, tx_ready;
    logic [7:0] txf_data;

    uart_fifo #(.WIDTH(8), .DEPTH(TX_DEPTH)) u_tx_fifo (
        .clk       (HCLK),
        .rst_n     (HRESETn),
        .push      (wr_txdata),
        .push_data (HWDATA[7:0]),
        .pop       (tx_ready),
        .pop_data  (txf_data),
        .empty     (txf_empty),
        .full      (txf_full)
    );

    uart_tx u_tx (
        .clk      (HCLK),
        .rst_n    (HRESETn),
        .bauddiv  (reg_bauddiv),
        .tx_valid (!txf_empty),
        .tx_data  (txf_data),
        .tx_ready (tx_ready),
        .busy     (tx_busy),
        .txd      (uart_txd)
    );

    // RX 経路
    logic       rx_valid, rx_ferr, rxf_empty, rxf_full;
    logic [7:0] rx_data, rxf_data;

    uart_rx u_rx (
        .clk          (HCLK),
        .rst_n        (HRESETn),
        .bauddiv      (reg_bauddiv),
        .rxd          (uart_rxd),
        .rx_valid     (rx_valid),
        .rx_data      (rx_data),
        .rx_frame_err (rx_ferr)
    );

    uart_fifo #(.WIDTH(8), .DEPTH(RX_DEPTH)) u_rx_fifo (
        .clk       (HCLK),
        .rst_n     (HRESETn),
        .push      (rx_valid),
        .push_data (rx_data),
        .pop       (rd_rxdata),
        .pop_data  (rxf_data),
        .empty     (rxf_empty),
        .full      (rxf_full)
    );

    // エラーフラグ (W1C)。ハードウェアのセットが優先
    always_ff @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            reg_overrun   <= 1'b0;
            reg_frame_err <= 1'b0;
        end else begin
            if (wr_status && HWDATA[4]) reg_overrun   <= 1'b0;
            if (wr_status && HWDATA[5]) reg_frame_err <= 1'b0;
            if (rx_valid && rxf_full)   reg_overrun   <= 1'b1;
            if (rx_valid && rx_ferr)    reg_frame_err <= 1'b1;
        end
    end

    // 読み出し
    wire [31:0] status = {26'd0, reg_frame_err, reg_overrun, rxf_full, !rxf_empty,
                          (txf_empty && !tx_busy), txf_full};

    always_comb begin
        HRDATA = 32'd0;
        if (read_phase) begin
            case (addr_phase)
                5'h04:   HRDATA = {24'd0, rxf_data};
                5'h08:   HRDATA = status;
                5'h0C:   HRDATA = {30'd0, reg_ctrl};
                5'h10:   HRDATA = {16'd0, reg_bauddiv};
                default: HRDATA = 32'd0;
            endcase
        end
    end

    assign uart_irq  = (reg_ctrl[0] && txf_empty) || (reg_ctrl[1] && !rxf_empty);
    assign HREADYOUT = 1'b1;
    assign HRESP     = 1'b0;

endmodule
