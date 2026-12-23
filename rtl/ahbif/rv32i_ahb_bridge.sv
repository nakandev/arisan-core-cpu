module rv32i_ahb_bridge (
    // CPU Interface (CPUコア側)
    // Instruction Memory Interface
    input  logic [31:0] cpu_imem_addr,
    output logic [31:0] cpu_imem_rdata,

    // Data Memory Interface
    input  logic [31:0] cpu_dmem_addr,
    input  logic [31:0] cpu_dmem_wdata,
    output logic [31:0] cpu_dmem_rdata,
    input  logic        cpu_dmem_we,
    input  logic        cpu_dmem_re,
    input  logic [3:0]  cpu_dmem_be,
    input  logic [2:0]  cpu_dmem_size,
    output logic        bus_stall,
    input  logic        pipeline_hold,

    // AHB-Lite Master Interfaces (指定の ahb_if を使用)
    ahb_if.lite_master  ahb_i, // Instruction Bus Master
    ahb_if.lite_master  ahb_d  // Data Bus Master
);

    // AHB HTRANS / HSIZE / HBURST / HPROT 定数定義
    localparam logic [1:0] HTRANS_IDLE   = 2'b00;
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
    localparam logic [2:0] HSIZE_WORD    = 3'b010;
    localparam logic [2:0] HBURST_SINGLE = 3'b000;
    localparam logic [3:0] HPROT_DEFAULT = 4'b0011;

    // どちらか一方でも HREADY=0 ならパイプラインをストール
    assign bus_stall = (!ahb_i.HREADY) || (!ahb_d.HREADY);

    // =========================================================================
    // 1. Instruction Memory AHB Bridge (Master 0)
    // =========================================================================
    // ストール中は現在のフェッチ先アドレスを維持し、HREADY=1 のときだけ次アドレスへ進める
    logic [31:0] imem_haddr_q;
    logic        imem_dp_valid_q;
    logic [31:0] imem_rdata_hold_q;

    always_ff @(posedge ahb_i.HCLK or negedge ahb_i.HRESETn) begin
        if (!ahb_i.HRESETn) begin
            imem_haddr_q      <= 32'd0;
            imem_dp_valid_q   <= 1'b0;
            imem_rdata_hold_q <= 32'd0;
        end else if (ahb_i.HREADY) begin
            // 直前サイクルのアドレスフェーズに対する読み出しデータを保持
            if (imem_dp_valid_q) begin
                imem_rdata_hold_q <= ahb_i.HRDATA;
            end

            // パイプラインがストールしていないときのみ次のフェッチアドレスを発行
            if (!bus_stall && !pipeline_hold) begin
                imem_haddr_q    <= cpu_imem_addr;
                imem_dp_valid_q <= 1'b1;
            end else begin
                imem_dp_valid_q <= 1'b0;
            end
        end
    end

    assign ahb_i.HADDR     = (!bus_stall && !pipeline_hold && ahb_i.HREADY) ? cpu_imem_addr : imem_haddr_q;
    assign ahb_i.HTRANS    = (!bus_stall && !pipeline_hold && ahb_i.HREADY) ? HTRANS_NONSEQ : HTRANS_IDLE;
    assign ahb_i.HWRITE    = 1'b0;
    assign ahb_i.HSIZE     = HSIZE_WORD;
    assign ahb_i.HBURST    = HBURST_SINGLE;
    assign ahb_i.HMASTLOCK = 1'b0;
    assign ahb_i.HPROT     = HPROT_DEFAULT;
    assign ahb_i.HWDATA    = 32'd0;

    // データフェーズ中はバス HRDATA を直接渡し、ストール等で次サイクルへ跨ぐ場合は保持値を返す
    assign cpu_imem_rdata = imem_dp_valid_q ? ahb_i.HRDATA : imem_rdata_hold_q;

    // =========================================================================
    // 2. Data Memory AHB Bridge (Master 1)
    // =========================================================================
    logic dmem_req;
    assign dmem_req = cpu_dmem_we || cpu_dmem_re || (cpu_dmem_be != 4'b0000);

    // 書き込みデータ位置合わせ
    logic [31:0] aligned_wdata;
    always_comb begin
        case (cpu_dmem_be)
            4'b0001: aligned_wdata = {4{cpu_dmem_wdata[7:0]}};
            4'b0010: aligned_wdata = {2{cpu_dmem_wdata[7:0], 8'd0}};
            4'b0100: aligned_wdata = {2{8'd0, cpu_dmem_wdata[7:0]}};
            4'b1000: aligned_wdata = {cpu_dmem_wdata[7:0], 24'd0};
            4'b0011: aligned_wdata = {2{cpu_dmem_wdata[15:0]}};
            4'b1100: aligned_wdata = {cpu_dmem_wdata[15:0], 16'd0};
            default: aligned_wdata = cpu_dmem_wdata;
        endcase
    end

    // AHB アドレスフェーズ／データフェーズ管理
    logic        dmem_addr_phase_q;
    logic        dmem_dp_read_q;
    logic [31:0] dmem_haddr_q;
    logic        dmem_hwrite_q;
    logic [2:0]  dmem_hsize_q;
    logic [31:0] hwdata_q;
    logic        dmem_rdata_latched_q;
    logic [31:0] dmem_rdata_hold_q;

    // 新規アドレスフェーズを発行できる条件：
    // dmem 側が HREADY=1 かつ、パイプライン全体がストールしていない（または直前がアイドル）
    wire accept_new_dmem = ahb_d.HREADY && (!bus_stall);

    always_ff @(posedge ahb_d.HCLK or negedge ahb_d.HRESETn) begin
        if (!ahb_d.HRESETn) begin
            dmem_addr_phase_q    <= 1'b0;
            dmem_dp_read_q       <= 1'b0;
            dmem_haddr_q         <= 32'd0;
            dmem_hwrite_q        <= 1'b0;
            dmem_hsize_q         <= HSIZE_WORD;
            hwdata_q             <= 32'd0;
            dmem_rdata_latched_q <= 1'b0;
            dmem_rdata_hold_q    <= 32'd0;
        end else if (ahb_d.HREADY) begin
            // 直前の読み出しデータフェーズが完了するタイミングでデータを保持
            if (dmem_dp_read_q) begin
                dmem_rdata_hold_q    <= ahb_d.HRDATA;
                dmem_rdata_latched_q <= 1'b1;
            end else if (!bus_stall) begin
                // パイプラインが次のステージへ進んだらラッチをクリア
                dmem_rdata_latched_q <= 1'b0;
            end

            // 新規転送の受け付け
            if (accept_new_dmem && dmem_req) begin
                dmem_addr_phase_q <= 1'b1;
                dmem_dp_read_q    <= cpu_dmem_re && !cpu_dmem_we;
                dmem_haddr_q      <= cpu_dmem_addr;
                dmem_hwrite_q     <= cpu_dmem_we;
                dmem_hsize_q      <= cpu_dmem_size;
                // データフェーズ用 HWDATA はアドレスフェーズ終了時点の aligned_wdata をラッチ
                hwdata_q          <= aligned_wdata;
            end else begin
                dmem_addr_phase_q <= 1'b0;
                dmem_dp_read_q    <= 1'b0;
            end
        end
    end

    assign ahb_d.HADDR     = accept_new_dmem ? cpu_dmem_addr : dmem_haddr_q;
    assign ahb_d.HTRANS    = (accept_new_dmem && dmem_req) ? HTRANS_NONSEQ : HTRANS_IDLE;
    assign ahb_d.HWRITE    = accept_new_dmem ? cpu_dmem_we : dmem_hwrite_q;
    assign ahb_d.HSIZE     = accept_new_dmem ? cpu_dmem_size : dmem_hsize_q;
    assign ahb_d.HBURST    = HBURST_SINGLE;
    assign ahb_d.HMASTLOCK = 1'b0;
    assign ahb_d.HPROT     = HPROT_DEFAULT;
    assign ahb_d.HWDATA    = hwdata_q;

    // 読み出しデータ出力：
    // データフェーズ中は ahb_d.HRDATA、ストール等で保持された後は dmem_rdata_hold_q を出力
    assign cpu_dmem_rdata = dmem_dp_read_q ? ahb_d.HRDATA :
                            (dmem_rdata_latched_q ? dmem_rdata_hold_q : ahb_d.HRDATA);

endmodule
