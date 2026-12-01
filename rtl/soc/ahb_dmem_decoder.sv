// =============================================================================
// ahb_dmem_decoder : データバス用 1マスタ -> 2スレーブ (RAM / UART) デコーダ
//   0x0000_0000 - 0x0000_FFFF : RAM
//   0x1000_0000 - 0x1000_0FFF : UART
//   それ以外                   : 即応答 (OKAY, 読み出しデータ 0)
// ホスト側/スレーブ側の HREADY は選択中スレーブの HREADYOUT を集約して駆動する。
// =============================================================================
module ahb_dmem_decoder (
    ahb_if s,       // CPU(マスタ) 側
    ahb_if m_ram,   // RAM スレーブ側
    ahb_if m_uart   // UART スレーブ側
);

    wire hsel_ram  = (s.HADDR[31:16] == 16'h0000);
    wire hsel_uart = (s.HADDR[31:12] == 20'h10000);

    logic sel_ram_q, sel_uart_q; // データフェーズ中のスレーブ

    wire hready = sel_ram_q  ? m_ram.HREADYOUT  :
                  sel_uart_q ? m_uart.HREADYOUT : 1'b1;

    always_ff @(posedge s.HCLK or negedge s.HRESETn) begin
        if (!s.HRESETn) begin
            sel_ram_q  <= 1'b0;
            sel_uart_q <= 1'b0;
        end else if (hready) begin
            sel_ram_q  <= s.HTRANS[1] && hsel_ram;
            sel_uart_q <= s.HTRANS[1] && hsel_uart;
        end
    end

    // RAM 側
    assign m_ram.HADDR     = s.HADDR;
    assign m_ram.HTRANS    = hsel_ram ? s.HTRANS : 2'b00;
    assign m_ram.HWRITE    = s.HWRITE;
    assign m_ram.HSIZE     = s.HSIZE;
    assign m_ram.HBURST    = s.HBURST;
    assign m_ram.HMASTLOCK = s.HMASTLOCK;
    assign m_ram.HPROT     = s.HPROT;
    assign m_ram.HWDATA    = s.HWDATA;
    assign m_ram.HREADY    = hready;

    // UART 側
    assign m_uart.HADDR     = s.HADDR;
    assign m_uart.HTRANS    = hsel_uart ? s.HTRANS : 2'b00;
    assign m_uart.HWRITE    = s.HWRITE;
    assign m_uart.HSIZE     = s.HSIZE;
    assign m_uart.HBURST    = s.HBURST;
    assign m_uart.HMASTLOCK = s.HMASTLOCK;
    assign m_uart.HPROT     = s.HPROT;
    assign m_uart.HWDATA    = s.HWDATA;
    assign m_uart.HREADY    = hready;

    // CPU 側への応答
    assign s.HRDATA    = sel_ram_q  ? m_ram.HRDATA  :
                         sel_uart_q ? m_uart.HRDATA : 32'd0;
    assign s.HRESP     = sel_ram_q  ? m_ram.HRESP   :
                         sel_uart_q ? m_uart.HRESP  : 2'b00;
    assign s.HREADYOUT = hready;
    assign s.HREADY    = hready;

endmodule
