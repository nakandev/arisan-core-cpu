// AHB-Lite interface
interface ahb_if #(
    parameter int AW = 32,
    parameter int DW = 32
) (
    input logic HCLK,
    input logic HRESETn
);

    logic [AW-1:0] HADDR;
    logic [1:0]    HTRANS;
    logic          HWRITE;
    logic [2:0]    HSIZE;
    logic [2:0]    HBURST;
    logic          HMASTLOCK;
    logic [3:0]    HPROT;
    logic [DW-1:0] HWDATA;
    logic [DW-1:0] HRDATA;
    logic          HREADY;     // 全スレーブの HREADYOUT を集約した信号 (外部から駆動)
    logic          HREADYOUT;  // スレーブ出力
    logic [1:0]    HRESP;

    modport lite_master (
        input  HCLK, HRESETn, HREADY, HRDATA, HRESP,
        output HADDR, HTRANS, HWRITE, HSIZE, HBURST, HMASTLOCK, HPROT, HWDATA
    );

    modport lite_slave (
        input  HCLK, HRESETn, HADDR, HTRANS, HWRITE, HSIZE, HBURST, HMASTLOCK,
               HPROT, HWDATA, HREADY,
        output HRDATA, HREADYOUT, HRESP
    );

endinterface
