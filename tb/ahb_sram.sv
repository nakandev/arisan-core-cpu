// =============================================================================
// File Name   : ahb_sram.sv
// Description : Behavioral AHB-Lite SRAM Slave Model with optional wait states
// =============================================================================

module ahb_sram #(
    parameter int MEM_BYTES   = 65536,       // 64KB
    parameter int BASE_ADDR   = 32'h0000_0000,
    parameter int RAND_WAIT   = 0,           // 1にするとランダムウェイトを挿入
    parameter int WAIT_PROB_N = 4,           // ウェイト発生率の逆数 (例: 4 -> 1/4)
    parameter int ALLOW_WRITE = 1            // 0にするとバス経由のmem書き込みを抑止
) (
    ahb_if.lite_slave bus
);

    // バイトアドレス空間（32-bitワード配列ではなくバイト配列で保持）
    logic [7:0] mem [0:MEM_BYTES-1];

    // 前サイクルのアドレスフェーズ情報をラッチ（データフェーズ用）
    logic        dp_active;
    logic        dp_write;
    logic [31:0] dp_addr;
    logic [2:0]  dp_size;

    // ランダムウェイト制御
    logic        next_ready_out;
    logic [31:0] lfsr;

    localparam logic [1:0] HTRANS_IDLE   = 2'b00;
    localparam logic [1:0] HTRANS_BUSY   = 2'b01;
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
    localparam logic [1:0] HTRANS_SEQ    = 2'b11;

    localparam logic [1:0] HRESP_OKAY    = 2'b00;

    // -------------------------------------------------------------------------
    // HREADYOUT 生成
    // -------------------------------------------------------------------------
    always_ff @(posedge bus.HCLK or negedge bus.HRESETn) begin
        if (!bus.HRESETn) begin
            next_ready_out <= 1'b1;
            lfsr           <= 32'hACE1_0001;
        end else begin
            // 簡易LFSR
            lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};

            if (RAND_WAIT != 0) begin
                // 現在の転送が完了したタイミングで次のウェイトを決める
                if (bus.HREADY) begin
                    if ((bus.HTRANS == HTRANS_NONSEQ || bus.HTRANS == HTRANS_SEQ) &&
                        ((lfsr % WAIT_PROB_N) == 0)) begin
                        next_ready_out <= 1'b0; // 1サイクルウェイト
                    end else begin
                        next_ready_out <= 1'b1;
                    end
                end else begin
                    // ウェイト中は1サイクル後に解除
                    next_ready_out <= 1'b1;
                end
            end else begin
                next_ready_out <= 1'b1;
            end
        end
    end

    // リセット直後は即応答可能にする
    assign bus.HREADYOUT = (!bus.HRESETn) ? 1'b1 : next_ready_out;
    assign bus.HRESP     = HRESP_OKAY;

    // -------------------------------------------------------------------------
    // アドレスフェーズのキャプチャとデータフェーズの書き込み実行
    // -------------------------------------------------------------------------
    function automatic int to_offset(input logic [31:0] addr);
        return int'(addr - BASE_ADDR);
    endfunction

    function automatic logic in_range(input logic [31:0] addr);
        int off;
        off = to_offset(addr);
        return (off >= 0) && (off < MEM_BYTES);
    endfunction

    always_ff @(posedge bus.HCLK or negedge bus.HRESETn) begin
        if (!bus.HRESETn) begin
            dp_active <= 1'b0;
            dp_write  <= 1'b0;
            dp_addr   <= 32'd0;
            dp_size   <= 3'd2;
        end else if (bus.HREADY) begin
            // 直前の書き込みデータフェーズを実行
            if ((ALLOW_WRITE != 0) && dp_active && dp_write && in_range(dp_addr)) begin
                int off;
                off = to_offset(dp_addr);
                case (dp_size)
                    3'b000: begin // Byte (8-bit)
                        mem[off] <= bus.HWDATA[8*dp_addr[1:0] +: 8];
                    end
                    3'b001: begin // Halfword (16-bit)
                        if (off + 1 < MEM_BYTES) begin
                            mem[off + 0] <= bus.HWDATA[16*dp_addr[1] +: 8];
                            mem[off + 1] <= bus.HWDATA[16*dp_addr[1] + 8 +: 8];
                        end
                    end
                    3'b010: begin // Word (32-bit)
                        if (off + 3 < MEM_BYTES) begin
                            mem[off + 0] <= bus.HWDATA[7:0];
                            mem[off + 1] <= bus.HWDATA[15:8];
                            mem[off + 2] <= bus.HWDATA[23:16];
                            mem[off + 3] <= bus.HWDATA[31:24];
                        end
                    end
                    default: begin
                        if (off + 3 < MEM_BYTES) begin
                            mem[off + 0] <= bus.HWDATA[7:0];
                            mem[off + 1] <= bus.HWDATA[15:8];
                            mem[off + 2] <= bus.HWDATA[23:16];
                            mem[off + 3] <= bus.HWDATA[31:24];
                        end
                    end
                endcase
            end

            // 新しい有効転送のアドレスフェーズをサンプリング
            if (bus.HTRANS == HTRANS_NONSEQ || bus.HTRANS == HTRANS_SEQ) begin
                dp_active <= 1'b1;
                dp_write  <= bus.HWRITE;
                dp_addr   <= bus.HADDR;
                dp_size   <= bus.HSIZE;
            end else begin
                dp_active <= 1'b0;
                dp_write  <= 1'b0;
            end
        end
    end

    // -------------------------------------------------------------------------
    // 読み出しデータ出力（データフェーズ中はdp_addrを参照）
    // -------------------------------------------------------------------------
    int rd_off;

    always_comb begin
        bus.HRDATA = 32'd0;
        rd_off = 0;
        if (dp_active && !dp_write && in_range(dp_addr)) begin
            rd_off = to_offset(dp_addr) & ~3; // バイトレーン位置はワード境界に揃えて返す
            if (rd_off + 3 < MEM_BYTES) begin
                bus.HRDATA = {mem[rd_off + 3], mem[rd_off + 2], mem[rd_off + 1], mem[rd_off + 0]};
            end
        end
    end

    // -------------------------------------------------------------------------
    // テストベンチ用ヘルパタスク
    // -------------------------------------------------------------------------
    task automatic write_byte(input int idx, input byte data);
        if (idx >= 0 && idx < MEM_BYTES) begin
            mem[idx] = data;
        end
    endtask

    function automatic byte read_byte(input int idx);
        if (idx >= 0 && idx < MEM_BYTES) return mem[idx];
        return 8'h00;
    endfunction

    task automatic clear_mem();
        for (int i = 0; i < MEM_BYTES; i++) begin
            mem[i] = 8'h00;
        end
    endtask

endmodule
