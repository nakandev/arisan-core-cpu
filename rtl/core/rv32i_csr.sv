// =============================================================================
// rv32i_csr : M-mode 専用の最小 CSR ファイル
//   mstatus(MIE/MPIE, MPP=M固定) misa mie mtvec(direct/vectored) mscratch
//   mepc mcause mtval mip(割り込み入力の反映) mcycle/minstret(+h, 読み出し用シャドウ)
//   mvendorid marchid mimpid mhartid mstatush
//   未実装 CSR へのアクセスは exists=0 で通知し、コア側で不正命令例外にする
// =============================================================================
module rv32i_csr (
    input  logic        clk,
    input  logic        rst_n,

    // CSR 命令アクセス (EX ステージ)
    input  logic [11:0] addr,
    output logic [31:0] rdata,
    output logic        exists,
    output logic        read_only,
    input  logic        we,          // 書き込みコミット
    input  logic [1:0]  op,          // 01: RW, 10: RS, 11: RC
    input  logic [31:0] src,

    // トラップ / mret
    input  logic        trap_enter,
    input  logic [31:0] trap_epc,
    input  logic [31:0] trap_cause,
    input  logic [31:0] trap_tval,
    input  logic        mret,

    input  logic        instret_inc,

    // 割り込み入力
    input  logic        irq_ext,
    input  logic        irq_timer,
    input  logic        irq_sw,
    output logic        irq_take,
    output logic [31:0] irq_cause,

    output logic [31:0] mtvec_o,
    output logic [31:0] mepc_o
);

    localparam logic [11:0] CSR_MSTATUS    = 12'h300;
    localparam logic [11:0] CSR_MISA       = 12'h301;
    localparam logic [11:0] CSR_MIE        = 12'h304;
    localparam logic [11:0] CSR_MTVEC      = 12'h305;
    localparam logic [11:0] CSR_MSTATUSH   = 12'h310;
    localparam logic [11:0] CSR_MSCRATCH   = 12'h340;
    localparam logic [11:0] CSR_MEPC       = 12'h341;
    localparam logic [11:0] CSR_MCAUSE     = 12'h342;
    localparam logic [11:0] CSR_MTVAL      = 12'h343;
    localparam logic [11:0] CSR_MIP        = 12'h344;
    localparam logic [11:0] CSR_MCYCLE     = 12'hB00;
    localparam logic [11:0] CSR_MINSTRET   = 12'hB02;
    localparam logic [11:0] CSR_MCYCLEH    = 12'hB80;
    localparam logic [11:0] CSR_MINSTRETH  = 12'hB82;
    localparam logic [11:0] CSR_CYCLE      = 12'hC00;
    localparam logic [11:0] CSR_INSTRET    = 12'hC02;
    localparam logic [11:0] CSR_CYCLEH     = 12'hC80;
    localparam logic [11:0] CSR_INSTRETH   = 12'hC82;
    localparam logic [11:0] CSR_MVENDORID  = 12'hF11;
    localparam logic [11:0] CSR_MARCHID    = 12'hF12;
    localparam logic [11:0] CSR_MIMPID     = 12'hF13;
    localparam logic [11:0] CSR_MHARTID    = 12'hF14;

    // mie / mip のビット: MSI=3, MTI=7, MEI=11
    localparam logic [31:0] IRQ_MASK = 32'h0000_0888;

    logic        mie_q, mpie_q;
    logic [31:0] mie_reg, mtvec_q, mscratch_q, mepc_q, mcause_q, mtval_q;
    logic [63:0] mcycle_q, minstret_q;

    logic [31:0] mip_w;
    assign mip_w = {20'd0, irq_ext, 3'd0, irq_timer, 3'd0, irq_sw, 3'd0};

    wire [31:0] mstatus_w = {19'd0, 2'b11, 3'd0, mpie_q, 3'd0, mie_q, 3'd0};

    assign mtvec_o = mtvec_q;
    assign mepc_o  = mepc_q;
    assign read_only = (addr[11:10] == 2'b11);

    always_comb begin
        exists = 1'b1;
        rdata  = 32'd0;
        case (addr)
            CSR_MSTATUS:   rdata = mstatus_w;
            CSR_MISA:      rdata = 32'h4000_1100; // MXL=32, I, M
            CSR_MIE:       rdata = mie_reg;
            CSR_MTVEC:     rdata = mtvec_q;
            CSR_MSTATUSH:  rdata = 32'd0;
            CSR_MSCRATCH:  rdata = mscratch_q;
            CSR_MEPC:      rdata = mepc_q;
            CSR_MCAUSE:    rdata = mcause_q;
            CSR_MTVAL:     rdata = mtval_q;
            CSR_MIP:       rdata = mip_w;
            CSR_MCYCLE,   CSR_CYCLE:    rdata = mcycle_q[31:0];
            CSR_MCYCLEH,  CSR_CYCLEH:   rdata = mcycle_q[63:32];
            CSR_MINSTRET, CSR_INSTRET:  rdata = minstret_q[31:0];
            CSR_MINSTRETH,CSR_INSTRETH: rdata = minstret_q[63:32];
            CSR_MVENDORID, CSR_MARCHID, CSR_MIMPID, CSR_MHARTID: rdata = 32'd0;
            default:       exists = 1'b0;
        endcase
    end

    logic [31:0] wdata;
    always_comb begin
        case (op)
            2'b01:   wdata = src;
            2'b10:   wdata = rdata | src;
            2'b11:   wdata = rdata & ~src;
            default: wdata = rdata;
        endcase
    end

    // 割り込み: MEI > MSI > MTI
    wire [31:0] pending = mip_w & mie_reg;
    assign irq_take = mie_q && (|pending);
    always_comb begin
        if      (pending[11]) irq_cause = 32'h8000_000B;
        else if (pending[3])  irq_cause = 32'h8000_0003;
        else                  irq_cause = 32'h8000_0007;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mie_q      <= 1'b0;
            mpie_q     <= 1'b0;
            mie_reg    <= 32'd0;
            mtvec_q    <= 32'd0;
            mscratch_q <= 32'd0;
            mepc_q     <= 32'd0;
            mcause_q   <= 32'd0;
            mtval_q    <= 32'd0;
            mcycle_q   <= 64'd0;
            minstret_q <= 64'd0;
        end else begin
            mcycle_q <= mcycle_q + 64'd1;
            if (instret_inc) minstret_q <= minstret_q + 64'd1;

            if (trap_enter) begin
                mepc_q   <= {trap_epc[31:2], 2'b00};
                mcause_q <= trap_cause;
                mtval_q  <= trap_tval;
                mpie_q   <= mie_q;
                mie_q    <= 1'b0;
            end else if (mret) begin
                mie_q  <= mpie_q;
                mpie_q <= 1'b1;
            end else if (we) begin
                case (addr)
                    CSR_MSTATUS: begin
                        mie_q  <= wdata[3];
                        mpie_q <= wdata[7];
                    end
                    CSR_MIE:      mie_reg    <= wdata & IRQ_MASK;
                    CSR_MTVEC:    mtvec_q    <= {wdata[31:2], 1'b0, wdata[0]};
                    CSR_MSCRATCH: mscratch_q <= wdata;
                    CSR_MEPC:     mepc_q     <= {wdata[31:2], 2'b00};
                    CSR_MCAUSE:   mcause_q   <= wdata;
                    CSR_MTVAL:    mtval_q    <= wdata;
                    CSR_MCYCLE:    mcycle_q[31:0]    <= wdata;
                    CSR_MCYCLEH:   mcycle_q[63:32]   <= wdata;
                    CSR_MINSTRET:  minstret_q[31:0]  <= wdata;
                    CSR_MINSTRETH: minstret_q[63:32] <= wdata;
                    default: ;
                endcase
            end
        end
    end

endmodule
