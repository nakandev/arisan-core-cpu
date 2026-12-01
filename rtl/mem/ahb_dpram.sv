// =============================================================================
// ahb_dpram : BRAM 推論用デュアルポート RAM (AHB-Lite スレーブ x2)
//   ポート a : 命令フェッチ用 (読み出しのみ)
//   ポート b : データアクセス用 (バイト/ハーフ/ワードの読み書き)
// 読み出しはアドレスフェーズで同期読み出し、データフェーズで返す。
// 書き込みはデータフェーズ終了時にコミットされるため、直後のアドレスフェーズで
// 同一ワードを読む場合は書き込みデータをフォワードする。
// =============================================================================
module ahb_dpram #(
    parameter int    MEM_BYTES = 65536,
    parameter string INIT_FILE = ""      // 32bit ワード単位の $readmemh 用ファイル
) (
    ahb_if.lite_slave a,
    ahb_if.lite_slave b
);

    localparam int WORDS = MEM_BYTES / 4;
    localparam int AW    = $clog2(WORDS);

    logic [31:0] mem [0:WORDS-1];

    initial begin
        for (int i = 0; i < WORDS; i++) mem[i] = 32'd0;
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end

    // -------------------------------------------------------------------------
    // ポート a (命令)
    // -------------------------------------------------------------------------
    logic [31:0] a_rdata_q;

    always_ff @(posedge a.HCLK) begin
        if (a.HREADY) a_rdata_q <= mem[a.HADDR[AW+1:2]];
    end

    assign a.HRDATA    = a_rdata_q;
    assign a.HREADYOUT = 1'b1;
    assign a.HRESP     = 2'b00;

    // -------------------------------------------------------------------------
    // ポート b (データ)
    // -------------------------------------------------------------------------
    logic          dp_active, dp_write;
    logic [AW-1:0] dp_widx;
    logic [1:0]    dp_off;
    logic [2:0]    dp_size;
    logic [3:0]    dp_be;

    always_ff @(posedge b.HCLK or negedge b.HRESETn) begin
        if (!b.HRESETn) begin
            dp_active <= 1'b0;
            dp_write  <= 1'b0;
            dp_widx   <= '0;
            dp_off    <= 2'd0;
            dp_size   <= 3'd2;
        end else if (b.HREADY) begin
            dp_active <= b.HTRANS[1];
            dp_write  <= b.HTRANS[1] && b.HWRITE;
            dp_widx   <= b.HADDR[AW+1:2];
            dp_off    <= b.HADDR[1:0];
            dp_size   <= b.HSIZE;
        end
    end

    always_comb begin
        case (dp_size[1:0])
            2'b00:   dp_be = 4'b0001 << dp_off;
            2'b01:   dp_be = 4'b0011 << {dp_off[1], 1'b0};
            default: dp_be = 4'b1111;
        endcase
    end

    wire wr_commit = b.HREADY && dp_active && dp_write;

    // BRAM 本体: 書き込みと同期読み出し (read-first)
    logic [31:0] b_raw_q;

    always_ff @(posedge b.HCLK) begin
        if (wr_commit) begin
            for (int i = 0; i < 4; i++) begin
                if (dp_be[i]) mem[dp_widx][8*i +: 8] <= b.HWDATA[8*i +: 8];
            end
        end
        if (b.HREADY) b_raw_q <= mem[b.HADDR[AW+1:2]];
    end

    // 書き込み直後の同一ワード読み出しのフォワード
    logic [3:0]  fwd_be_q;
    logic [31:0] fwd_data_q;

    always_ff @(posedge b.HCLK or negedge b.HRESETn) begin
        if (!b.HRESETn) begin
            fwd_be_q   <= 4'b0000;
            fwd_data_q <= 32'd0;
        end else if (b.HREADY) begin
            fwd_be_q   <= (wr_commit && (dp_widx == b.HADDR[AW+1:2])) ? dp_be : 4'b0000;
            fwd_data_q <= b.HWDATA;
        end
    end

    always_comb begin
        for (int i = 0; i < 4; i++) begin
            b.HRDATA[8*i +: 8] = fwd_be_q[i] ? fwd_data_q[8*i +: 8] : b_raw_q[8*i +: 8];
        end
    end

    assign b.HREADYOUT = 1'b1;
    assign b.HRESP     = 2'b00;

endmodule
