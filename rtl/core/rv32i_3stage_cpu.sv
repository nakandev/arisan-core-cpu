module rv32i_3stage_cpu (
    input  logic        clk,
    input  logic        rst_n,

    // 命令メモリ インターフェース
    output logic [31:0] imem_addr,
    input  logic [31:0] imem_rdata,
    input  logic        stall,
    output logic        pipeline_hold,

    // データメモリ インターフェース
    output logic [31:0] dmem_addr,
    output logic [31:0] dmem_wdata,
    input  logic [31:0] dmem_rdata,
    output logic        dmem_we,
    output logic        dmem_re,
    output logic [3:0]  dmem_be,
    output logic [2:0]  dmem_size,
    output logic        ecall_out,

    // 割り込み入力 (レベル)
    input  logic        irq_ext,
    input  logic        irq_timer,
    input  logic        irq_sw
);

    // =========================================================================
    // 1. IF Stage (Instruction Fetch)
    // =========================================================================
    logic [31:0] pc, pc_next;
    logic        flush_if_ex;
    wire         pipeline_stall = stall || pipeline_hold;

    // 分岐/ジャンプ信号 (EXステージからフィードバック)
    logic        ex_take_branch;
    logic [31:0] ex_target_pc;
    logic        ex_br_taken;
    logic [31:0] ex_br_target;

    always_comb begin
        if (ex_take_branch) begin
            pc_next = ex_target_pc;
        end else begin
            pc_next = pc + 32'd4;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc <= 32'h0000_0000;
        end else if (!pipeline_stall) begin
            pc <= pc_next;
        end
    end

    assign imem_addr   = pc;
    assign flush_if_ex = ex_take_branch && !pipeline_stall;

    // IF段: imem_rdata と対応するアドレスを1サイクル保持
    logic [31:0] fetch_pc;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fetch_pc <= 32'h0000_0000;
        end else if (!pipeline_stall) begin
            fetch_pc <= pc;
        end
    end

    // IF/EX パイプラインレジスタ
    typedef struct packed {
        logic [31:0] pc;
        logic [31:0] inst;
    } if_ex_reg_t;

    if_ex_reg_t if_ex;

    // 命令メモリは1サイクル遅れで応答するため、分岐直後に返ってくる
    // 分岐先ではないアドレスの命令(ワンサイクル分)を破棄する
    logic kill_fetch;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            kill_fetch <= 1'b0;
        end else if (!pipeline_stall) begin
            kill_fetch <= ex_take_branch;
        end
    end

    // リセット直後の最初の1サイクルは imem_rdata が有効な命令ではない
    logic fetch_v;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) fetch_v <= 1'b0;
        else if (!pipeline_stall) fetch_v <= 1'b1;
    end

    // EX ステージの命令が有効(バブルでない)か。割り込み受付や minstret に使う
    logic if_ex_valid;

    // flush と同じ同期制御にそろえる (非同期リセットと混在させると Vivado が誤合成する)
    always_ff @(posedge clk) begin
        if (!rst_n || flush_if_ex || (kill_fetch && !pipeline_stall)) begin
            if_ex.pc    <= 32'h0000_0000;
            if_ex.inst  <= 32'h0000_0013; // NOP (addi x0, x0, 0)
            if_ex_valid <= 1'b0;
        end else if (!pipeline_stall) begin
            if_ex.pc    <= fetch_pc;
            if_ex.inst  <= fetch_v ? imem_rdata : 32'h0000_0013;
            if_ex_valid <= fetch_v;
        end
    end

    // =========================================================================
    // 2. EX Stage (Decode / Execute)
    // =========================================================================
    // フィールド抽出
    logic [6:0]  opcode;
    logic [2:0]  funct3;
    logic [6:0]  funct7;
    logic [4:0]  rs1_addr, rs2_addr, rd_addr;
    logic [31:0] imm_i, imm_s, imm_b, imm_u, imm_j;

    assign opcode   = if_ex.inst[6:0];
    assign funct3   = if_ex.inst[14:12];
    assign funct7   = if_ex.inst[31:25];
    assign rs1_addr = if_ex.inst[19:15];
    assign rs2_addr = if_ex.inst[24:20];
    assign rd_addr  = if_ex.inst[11:7];

    // 即値生成
    assign imm_i = {{20{if_ex.inst[31]}}, if_ex.inst[31:20]};
    assign imm_s = {{20{if_ex.inst[31]}}, if_ex.inst[31:25], if_ex.inst[11:7]};
    assign imm_b = {{19{if_ex.inst[31]}}, if_ex.inst[31], if_ex.inst[7], if_ex.inst[30:25], if_ex.inst[11:8], 1'b0};
    assign imm_u = {if_ex.inst[31:12], 12'b0};
    assign imm_j = {{11{if_ex.inst[31]}}, if_ex.inst[31], if_ex.inst[19:12], if_ex.inst[20], if_ex.inst[30:21], 1'b0};

    // レジスタファイル
    logic [31:0] rf [31:0];
    logic [31:0] rf_rs1_data, rf_rs2_data;

    // レジスタ読み出し
    assign rf_rs1_data = (rs1_addr == 5'd0) ? 32'd0 : rf[rs1_addr];
    assign rf_rs2_data = (rs2_addr == 5'd0) ? 32'd0 : rf[rs2_addr];

    // フォワーディング (EX/WBパイプラインハザード対策)
    logic [31:0] ex_rs1_data, ex_rs2_data;
    logic [31:0] wb_final_data; // WBステージからのバイパスデータ
    logic        ex_wb_reg_write;
    logic [4:0]  ex_wb_rd_addr;

    always_comb begin
        if (ex_wb_reg_write && (ex_wb_rd_addr != 5'd0) && (ex_wb_rd_addr == rs1_addr))
            ex_rs1_data = wb_final_data;
        else
            ex_rs1_data = rf_rs1_data;

        if (ex_wb_reg_write && (ex_wb_rd_addr != 5'd0) && (ex_wb_rd_addr == rs2_addr))
            ex_rs2_data = wb_final_data;
        else
            ex_rs2_data = rf_rs2_data;
    end

    // =========================================================================
    // 2a. 命令デコード / CSR / 例外・割り込み (M-mode のみ)
    // =========================================================================
    localparam logic [6:0] OP_LUI = 7'b0110111, OP_AUIPC = 7'b0010111, OP_JAL = 7'b1101111,
                           OP_JALR = 7'b1100111, OP_BRANCH = 7'b1100011, OP_LOAD = 7'b0000011,
                           OP_STORE = 7'b0100011, OP_OPIMM = 7'b0010011, OP_OP = 7'b0110011,
                           OP_MISC = 7'b0001111, OP_SYSTEM = 7'b1110011;

    wire is_load   = (opcode == OP_LOAD);
    wire is_store  = (opcode == OP_STORE);
    wire is_system = (opcode == OP_SYSTEM);
    wire is_csr    = is_system && (funct3 != 3'b000);

    wire is_ecall  = (if_ex.inst == 32'h0000_0073);
    wire is_ebreak = (if_ex.inst == 32'h0010_0073);
    wire is_mret   = (if_ex.inst == 32'h3020_0073);
    wire is_wfi    = (if_ex.inst == 32'h1050_0073);

    logic [31:0] alu_operand_a, alu_operand_b;
    logic [31:0] alu_result, mem_addr;
    logic        ex_illegal;
    logic [31:0] csr_rdata;
    logic        csr_exists, csr_read_only;

    wire csr_write_en = (funct3[1:0] == 2'b01) || (rs1_addr != 5'd0);

    always_comb begin
        ex_illegal = 1'b0;
        case (opcode)
            OP_LUI, OP_AUIPC, OP_JAL: ex_illegal = 1'b0;
            OP_JALR:   ex_illegal = (funct3 != 3'b000);
            OP_BRANCH: ex_illegal = (funct3 == 3'b010) || (funct3 == 3'b011);
            OP_LOAD:   ex_illegal = (funct3 == 3'b011) || (funct3 == 3'b110) || (funct3 == 3'b111);
            OP_STORE:  ex_illegal = (funct3 > 3'b010);
            OP_OPIMM: begin
                if (funct3 == 3'b001)      ex_illegal = (funct7 != 7'b0000000);
                else if (funct3 == 3'b101) ex_illegal = (funct7 != 7'b0000000) && (funct7 != 7'b0100000);
            end
            OP_OP: begin
                if (funct7 == 7'b0000000)      ex_illegal = 1'b0;
                else if (funct7 == 7'b0100000) ex_illegal = (funct3 != 3'b000) && (funct3 != 3'b101);
                else if (funct7 == 7'b0000001) ex_illegal = 1'b0;
                else                           ex_illegal = 1'b1;
            end
            OP_MISC:   ex_illegal = (funct3 > 3'b001);
            OP_SYSTEM: begin
                if (funct3 == 3'b000)
                    ex_illegal = !(is_ecall || is_ebreak || is_mret || is_wfi);
                else if (funct3 == 3'b100)
                    ex_illegal = 1'b1;
                else
                    ex_illegal = !csr_exists || (csr_write_en && csr_read_only);
            end
            default:   ex_illegal = 1'b1;
        endcase
    end

    // 例外要因 (優先順位: 不正命令 > ecall/ebreak > 分岐先ミスアライン > load/store ミスアライン)
    logic        ex_exc;
    logic [3:0]  ex_exc_cause;
    logic [31:0] ex_exc_tval;

    wire misal_ls = (funct3[1:0] == 2'b10) ? (mem_addr[1:0] != 2'b00) :
                    (funct3[1:0] == 2'b01) ? mem_addr[0] : 1'b0;

    always_comb begin
        ex_exc       = 1'b0;
        ex_exc_cause = 4'd0;
        ex_exc_tval  = 32'd0;
        if (if_ex_valid) begin
            if (ex_illegal) begin
                ex_exc = 1'b1; ex_exc_cause = 4'd2; ex_exc_tval = if_ex.inst;
            end else if (is_ecall) begin
                ex_exc = 1'b1; ex_exc_cause = 4'd11;
            end else if (is_ebreak) begin
                ex_exc = 1'b1; ex_exc_cause = 4'd3;
            end else if (ex_br_taken && ex_br_target[1]) begin
                ex_exc = 1'b1; ex_exc_cause = 4'd0; ex_exc_tval = ex_br_target;
            end else if (is_load && misal_ls) begin
                ex_exc = 1'b1; ex_exc_cause = 4'd4; ex_exc_tval = mem_addr;
            end else if (is_store && misal_ls) begin
                ex_exc = 1'b1; ex_exc_cause = 4'd6; ex_exc_tval = mem_addr;
            end
        end
    end

    logic        csr_irq_take;
    logic [31:0] csr_irq_cause, csr_mtvec, csr_mepc;
    logic        div_active;

    wire ex_irq  = if_ex_valid && csr_irq_take && !div_active;
    wire ex_trap = ex_irq || ex_exc;
    wire ex_mret = if_ex_valid && is_mret && !ex_trap;

    wire [31:0] trap_cause = ex_irq ? csr_irq_cause : {28'd0, ex_exc_cause};
    wire [31:0] trap_tval  = ex_irq ? 32'd0 : ex_exc_tval;
    wire [31:0] trap_vec   = {csr_mtvec[31:2], 2'b00} +
                             ((ex_irq && csr_mtvec[0]) ? {25'd0, csr_irq_cause[4:0], 2'b00} : 32'd0);

    wire ex_commit = !pipeline_stall;

    rv32i_csr u_csr (
        .clk         (clk),
        .rst_n       (rst_n),
        .addr        (if_ex.inst[31:20]),
        .rdata       (csr_rdata),
        .exists      (csr_exists),
        .read_only   (csr_read_only),
        .we          (if_ex_valid && is_csr && !ex_trap && ex_commit && csr_write_en),
        .op          (funct3[1:0]),
        .src         (funct3[2] ? {27'd0, rs1_addr} : ex_rs1_data),
        .trap_enter  (ex_trap && ex_commit),
        .trap_epc    (if_ex.pc),
        .trap_cause  (trap_cause),
        .trap_tval   (trap_tval),
        .mret        (ex_mret && ex_commit),
        .instret_inc (if_ex_valid && !ex_trap && ex_commit),
        .irq_ext     (irq_ext),
        .irq_timer   (irq_timer),
        .irq_sw      (irq_sw),
        .irq_take    (csr_irq_take),
        .irq_cause   (csr_irq_cause),
        .mtvec_o     (csr_mtvec),
        .mepc_o      (csr_mepc)
    );

    // ALU Logic
    logic signed [31:0] sra_result; // 三項演算子内で混在すると論理シフトになるため分離
    assign sra_result = $signed(alu_operand_a) >>> alu_operand_b[4:0];

    function automatic [31:0] abs32(input logic [31:0] value);
        begin
            abs32 = value[31] ? (~value + 32'd1) : value;
        end
    endfunction

    function automatic [63:0] neg64(input logic [63:0] value);
        begin
            neg64 = ~value + 64'd1;
        end
    endfunction

    // 32 x 32 の符号なし乗算。低32ビットと各符号付き高32ビットを生成する。
    function automatic [63:0] mul_u32(input logic [31:0] lhs, rhs);
        integer i;
        logic [63:0] acc;
        begin
            acc = 64'd0;
            for (i = 0; i < 32; i = i + 1)
                if (rhs[i])
                    acc = acc + ({32'd0, lhs} << i);
            mul_u32 = acc;
        end
    endfunction

    wire is_op_m = (opcode == 7'b0110011) && (funct7 == 7'b0000001);
    wire is_div = if_ex_valid && is_op_m && funct3[2];
    logic [63:0] mul_u_result, mul_ss_result, mul_su_result;
    logic [2:0]  div_steps;
    logic [31:0] div_quotient, div_remainder, div_divisor;
    logic        div_neg_quotient, div_neg_remainder, div_by_zero;
    logic [31:0] div_next_quotient, div_next_remainder;
    logic [31:0] div_step_divisor, div_result;
    logic [32:0] div_trial;

    assign pipeline_hold = is_div && !ex_trap && (!div_active || div_steps != 3'd7);

    // 1サイクルに復元型除算を4段進める。商レジスタは未処理の被除数も保持する。
    always_comb begin
        div_next_quotient = div_active ? div_quotient :
                            ((!funct3[0]) ? abs32(ex_rs1_data) : ex_rs1_data);
        div_next_remainder = div_active ? div_remainder : 32'd0;
        div_step_divisor = div_active ? div_divisor :
                           ((!funct3[0]) ? abs32(ex_rs2_data) : ex_rs2_data);
        div_trial = 33'd0;
        for (int i = 0; i < 4; i++) begin
            div_trial = {div_next_remainder, div_next_quotient[31]};
            div_next_quotient = {div_next_quotient[30:0], 1'b0};
            if (div_trial >= {1'b0, div_step_divisor}) begin
                div_trial = div_trial - {1'b0, div_step_divisor};
                div_next_quotient[0] = 1'b1;
            end
            div_next_remainder = div_trial[31:0];
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            div_active        <= 1'b0;
            div_steps         <= 3'd0;
            div_quotient      <= 32'd0;
            div_remainder     <= 32'd0;
            div_divisor       <= 32'd0;
            div_neg_quotient  <= 1'b0;
            div_neg_remainder <= 1'b0;
            div_by_zero       <= 1'b0;
        end else if (!stall) begin
            if (is_div && !ex_trap) begin
                if (!div_active) begin
                    div_active        <= 1'b1;
                    div_steps         <= 3'd1;
                    div_divisor       <= div_step_divisor;
                    div_neg_quotient  <= !funct3[0] && (ex_rs1_data[31] ^ ex_rs2_data[31]);
                    div_neg_remainder <= !funct3[0] && ex_rs1_data[31];
                    div_by_zero       <= (ex_rs2_data == 32'd0);
                end else if (div_steps == 3'd7) begin
                    div_active <= 1'b0;
                end else begin
                    div_steps <= div_steps + 3'd1;
                end
                div_quotient  <= div_next_quotient;
                div_remainder <= div_next_remainder;
            end
        end
    end

    always_comb begin
        if (funct3[1])
            div_result = div_neg_remainder ? (~div_next_remainder + 32'd1) : div_next_remainder;
        else
            div_result = (div_neg_quotient && !div_by_zero) ? (~div_next_quotient + 32'd1) : div_next_quotient;
    end

    always_comb begin
        mul_u_result  = mul_u32(alu_operand_a, alu_operand_b);
        mul_ss_result = mul_u32(abs32(alu_operand_a), abs32(alu_operand_b));
        if (alu_operand_a[31] != alu_operand_b[31])
            mul_ss_result = neg64(mul_ss_result);

        mul_su_result = mul_u32(abs32(alu_operand_a), alu_operand_b);
        if (alu_operand_a[31])
            mul_su_result = neg64(mul_su_result);

    end

    always_comb begin
        case (opcode)
            7'b0110111: alu_operand_a = 32'd0;       // LUI
            7'b0010111: alu_operand_a = if_ex.pc;    // AUIPC
            default:    alu_operand_a = ex_rs1_data;
        endcase
    end

    always_comb begin
        case (opcode)
            7'b0010011, 7'b0000011: alu_operand_b = imm_i;                        // OP-IMM, Load
            7'b0110111, 7'b0010111: alu_operand_b = imm_u;                        // LUI, AUIPC
            7'b0100011: alu_operand_b = imm_s;                                    // Store
            default:    alu_operand_b = ex_rs2_data;                              // OP, Branch
        endcase
    end

    always_comb begin
        case (opcode)
            7'b0110111, 7'b0010111: alu_result = alu_operand_a + alu_operand_b; // LUI, AUIPC
            7'b0010011: begin // OP-IMM
                case (funct3)
                    3'b000: alu_result = alu_operand_a + alu_operand_b;
                    3'b001: alu_result = alu_operand_a << alu_operand_b[4:0];
                    3'b010: alu_result = ($signed(alu_operand_a) < $signed(alu_operand_b)) ? 32'd1 : 32'd0;
                    3'b011: alu_result = (alu_operand_a < alu_operand_b) ? 32'd1 : 32'd0;
                    3'b100: alu_result = alu_operand_a ^ alu_operand_b;
                    3'b101: alu_result = funct7[5] ? sra_result : (alu_operand_a >> alu_operand_b[4:0]);
                    3'b110: alu_result = alu_operand_a | alu_operand_b;
                    3'b111: alu_result = alu_operand_a & alu_operand_b;
                endcase
            end
            7'b0110011: begin // OP
                if (is_op_m) begin
                    case (funct3)
                        3'b000: alu_result = mul_u_result[31:0];       // MUL
                        3'b001: alu_result = mul_ss_result[63:32];     // MULH
                        3'b010: alu_result = mul_su_result[63:32];     // MULHSU
                        3'b011: alu_result = mul_u_result[63:32];      // MULHU
                        3'b100, 3'b101, 3'b110, 3'b111: alu_result = div_result;
                        default: alu_result = 32'd0;
                    endcase
                end else begin
                    case (funct3)
                        3'b000: alu_result = funct7[5] ? (alu_operand_a - alu_operand_b) : (alu_operand_a + alu_operand_b);
                        3'b001: alu_result = alu_operand_a << alu_operand_b[4:0];
                        3'b010: alu_result = ($signed(alu_operand_a) < $signed(alu_operand_b)) ? 32'd1 : 32'd0;
                        3'b011: alu_result = (alu_operand_a < alu_operand_b) ? 32'd1 : 32'd0;
                        3'b100: alu_result = alu_operand_a ^ alu_operand_b;
                        3'b101: alu_result = funct7[5] ? sra_result : (alu_operand_a >> alu_operand_b[4:0]);
                        3'b110: alu_result = alu_operand_a | alu_operand_b;
                        3'b111: alu_result = alu_operand_a & alu_operand_b;
                    endcase
                end
            end
            7'b0000011, 7'b0100011: alu_result = mem_addr;                     // Load/Store address
            7'b1110011: alu_result = csr_rdata;                                 // CSR 読み出し値
            default: alu_result = 32'd0;
        endcase
    end

    // 分岐・ジャンプ制御 logic
    always_comb begin
        ex_br_taken = 1'b0;
        ex_br_target   = 32'd0;
        case (opcode)
            7'b1101111: begin // JAL
                ex_br_taken = 1'b1;
                ex_br_target   = if_ex.pc + imm_j;
            end
            7'b1100111: begin // JALR
                ex_br_taken = 1'b1;
                ex_br_target   = (ex_rs1_data + imm_i) & ~32'd1;
            end
            7'b1100011: begin // Branch
                ex_br_target = if_ex.pc + imm_b;
                case (funct3)
                    3'b000:  ex_br_taken = (ex_rs1_data == ex_rs2_data);                   // BEQ
                    3'b001:  ex_br_taken = (ex_rs1_data != ex_rs2_data);                   // BNE
                    3'b100:  ex_br_taken = ($signed(ex_rs1_data) < $signed(ex_rs2_data));  // BLT
                    3'b101:  ex_br_taken = ($signed(ex_rs1_data) >= $signed(ex_rs2_data)); // BGE
                    3'b110:  ex_br_taken = (ex_rs1_data < ex_rs2_data);                    // BLTU
                    3'b111:  ex_br_taken = (ex_rs1_data >= ex_rs2_data);                   // BGEU
                    default: ex_br_taken = 1'b0;
                endcase
            end
            default: begin
                ex_br_taken = 1'b0;
                ex_br_target   = 32'd0;
            end
        endcase
    end

    // トラップ / mret / 分岐のリダイレクト統合
    assign ex_take_branch = ex_trap || ex_mret || ex_br_taken;
    assign ex_target_pc   = ex_trap ? trap_vec : (ex_mret ? csr_mepc : ex_br_target);

    // データメモリ制御線 (EXステージ出力)
    assign mem_addr   = ex_rs1_data + (is_store ? imm_s : imm_i);
    assign dmem_addr  = mem_addr;
    assign dmem_wdata = ex_rs2_data;
    assign dmem_we    = is_store && !ex_trap;   // STORE命令時のみ高値 (トラップ時は抑止)
    assign dmem_re    = is_load  && !ex_trap;   // LOAD命令時のみ高値 (トラップ時は抑止)
    assign dmem_size  = ((opcode == 7'b0100011) || (opcode == 7'b0000011)) ? {1'b0, funct3[1:0]} : 3'b010;
    assign ecall_out  = if_ex_valid && is_ecall;

    always_comb begin
        if (is_store && !ex_trap) begin
            case (funct3[1:0])
                2'b00:   dmem_be = 4'b0001 << mem_addr[1:0]; // SB
                2'b01:   dmem_be = 4'b0011 << mem_addr[1:0]; // SH
                2'b10:   dmem_be = 4'b1111;                    // SW
                default: dmem_be = 4'b0000;
            endcase
        end else begin
            dmem_be = 4'b0000;
        end
    end

    // EX/WB パイプラインレジスタ
    typedef struct packed {
        logic [31:0] pc;
        logic [31:0] alu_result;
        logic [4:0]  rd_addr;
        logic [6:0]  opcode;
        logic [2:0]  funct3;
        logic        reg_write;
    } ex_wb_reg_t;

    ex_wb_reg_t ex_wb;

    logic reg_write_candidate;
    assign reg_write_candidate = (opcode == 7'b0110011) || (opcode == 7'b0010011) ||
                                 (opcode == 7'b0000011) || (opcode == 7'b0110111) ||
                                 (opcode == 7'b0010111) || (opcode == 7'b1101111) ||
                                 (opcode == 7'b1100111) || is_csr;
    logic reg_write_commit;
    assign reg_write_commit = reg_write_candidate && !ex_trap;

    // ストール中は ex_wb の内容を保持し、reg_write を潰さないことで
    // WBステージのバイパスおよびストール解除後のコミットを維持する
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ex_wb.pc         <= 32'd0;
            ex_wb.alu_result <= 32'd0;
            ex_wb.rd_addr    <= 5'd0;
            ex_wb.opcode     <= 7'd0;
            ex_wb.funct3     <= 3'd0;
            ex_wb.reg_write  <= 1'b0;
        end else if (!stall && pipeline_hold) begin
            ex_wb.reg_write  <= 1'b0;
        end else if (!stall) begin
            ex_wb.pc         <= if_ex.pc;
            ex_wb.alu_result <= alu_result;
            ex_wb.rd_addr    <= rd_addr;
            ex_wb.opcode     <= opcode;
            ex_wb.funct3     <= funct3;
            ex_wb.reg_write  <= reg_write_commit;
        end
    end

    // Forwarding参照用
    assign ex_wb_reg_write = ex_wb.reg_write;
    assign ex_wb_rd_addr   = ex_wb.rd_addr;

    // =========================================================================
    // 3. WB Stage (Write Back)
    // =========================================================================
    logic [31:0] load_data;

    // メモリからのロードデータ処理 (符号拡張含む)
    always_comb begin
        case (ex_wb.funct3)
            3'b000: begin // LB
                case (ex_wb.alu_result[1:0])
                    2'b00: load_data = {{24{dmem_rdata[7]}},  dmem_rdata[7:0]};
                    2'b01: load_data = {{24{dmem_rdata[15]}}, dmem_rdata[15:8]};
                    2'b10: load_data = {{24{dmem_rdata[23]}}, dmem_rdata[23:16]};
                    2'b11: load_data = {{24{dmem_rdata[31]}}, dmem_rdata[31:24]};
                endcase
            end
            3'b001: begin // LH
                case (ex_wb.alu_result[1])
                    1'b0: load_data = {{16{dmem_rdata[15]}}, dmem_rdata[15:0]};
                    1'b1: load_data = {{16{dmem_rdata[31]}}, dmem_rdata[31:16]};
                endcase
            end
            3'b010: load_data = dmem_rdata; // LW
            3'b100: begin // LBU
                case (ex_wb.alu_result[1:0])
                    2'b00: load_data = {24'd0, dmem_rdata[7:0]};
                    2'b01: load_data = {24'd0, dmem_rdata[15:8]};
                    2'b10: load_data = {24'd0, dmem_rdata[23:16]};
                    2'b11: load_data = {24'd0, dmem_rdata[31:24]};
                endcase
            end
            3'b101: begin // LHU
                case (ex_wb.alu_result[1])
                    1'b0: load_data = {16'd0, dmem_rdata[15:0]};
                    1'b1: load_data = {16'd0, dmem_rdata[31:16]};
                endcase
            end
            default: load_data = dmem_rdata;
        endcase
    end

    // レジスタ書き戻しデータの選択
    always_comb begin
        if (ex_wb.opcode == 7'b0000011) begin
            wb_final_data = load_data;               // LOAD
        end else if (ex_wb.opcode == 7'b1101111 || ex_wb.opcode == 7'b1100111) begin
            wb_final_data = ex_wb.pc + 32'd4;        // JAL / JALR (戻りアドレス)
        end else begin
            wb_final_data = ex_wb.alu_result;        // ALU演算 / LUI / AUIPC
        end
    end

    // レジスタ書き込み実行（ストール中は書き込みを抑止し、非ストール時にコミット）
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < 32; i++) rf[i] <= 32'd0;
        end else if (!stall && ex_wb.reg_write && (ex_wb.rd_addr != 5'd0)) begin
            rf[ex_wb.rd_addr] <= wb_final_data;
        end
    end

endmodule
