module tb_divider;
    logic clk = 0;
    always #5 clk = ~clk;

    logic rst_n, stall, irq_sw;
    logic [31:0] imem_addr, imem_rdata, dmem_addr, dmem_wdata;
    logic dmem_we, dmem_re, ecall_out, pipeline_hold;
    logic [3:0] dmem_be;
    logic [2:0] dmem_size;
    logic [31:0] imem [0:63];

    rv32i_3stage_cpu dut (
        .clk, .rst_n, .stall, .pipeline_hold, .imem_addr, .imem_rdata,
        .dmem_addr, .dmem_wdata, .dmem_rdata(32'd100), .dmem_we, .dmem_re,
        .dmem_be, .dmem_size, .ecall_out, .irq_ext(1'b0),
        .irq_timer(1'b0), .irq_sw
    );

    always_ff @(posedge clk) begin
        if (!stall && !pipeline_hold)
            imem_rdata <= imem[imem_addr[7:2]];
    end

    task automatic init_program;
        for (int i = 0; i < 64; i++) imem[i] = 32'h0000_0013;
        // Enable software interrupts and set mtvec to 0x80.
        imem[0]  = 32'h08000513; // addi x10,x0,128
        imem[1]  = 32'h30551073; // csrw mtvec,x10
        imem[2]  = 32'h00800513; // addi x10,x0,8
        imem[3]  = 32'h30451073; // csrw mie,x10
        imem[4]  = 32'h30052073; // csrs mstatus,x10
        imem[5]  = 32'h00700113; // addi x2,x0,7
        imem[6]  = 32'h00002083; // lw x1,0(x0) = 100
        imem[7]  = 32'h0220c1b3; // div x3,x1,x2 = 14
        imem[8]  = 32'h00118213; // addi x4,x3,1 = 15
        imem[9]  = 32'h022252b3; // divu x5,x4,x2 = 2
        imem[10] = 32'h00000073; // ecall
        imem[32] = 32'h00160613; // addi x12,x12,1
        imem[33] = 32'h30200073; // mret
    endtask

    initial begin : test
        int div_cycles;
        int completed;
        int stall_cycles;
        int interrupts;
        int cycles;
        logic injected, injected_final, clear_irq;

        init_program();
        rst_n = 0;
        stall = 0;
        irq_sw = 0;
        imem_rdata = 32'h00000013;
        div_cycles = 0;
        completed = 0;
        stall_cycles = 0;
        interrupts = 0;
        injected = 0;
        injected_final = 0;
        clear_irq = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        wait (dut.div_active);
        @(negedge clk);
        rst_n = 0;
        repeat (2) @(negedge clk);
        if (dut.div_active) $fatal(1, "reset did not cancel division");
        rst_n = 1;

        for (cycles = 0; cycles < 300; cycles++) begin
            @(negedge clk);
            if (clear_irq) begin
                irq_sw = 0;
                clear_irq = 0;
            end
            if (dut.div_active && dut.div_steps == 2'd1 && !injected) begin
                stall = 1;
                stall_cycles = 2;
                irq_sw = 1;
                injected = 1;
            end else if (dut.div_active && dut.div_steps == 2'd3 &&
                         completed == 1 && !injected_final) begin
                stall = 1;
                stall_cycles = 2;
                injected_final = 1;
            end else if (stall_cycles > 0) begin
                stall_cycles--;
                if (stall_cycles == 0) stall = 0;
            end

            #1;
            if (dut.ex_irq && !stall) begin
                interrupts++;
                if (dut.if_ex.pc != 32'd32)
                    $fatal(1, "interrupt mepc %h, expected 0x20", dut.if_ex.pc);
                clear_irq = 1;
            end

            if (dut.is_div && !stall && !dut.ex_trap) begin
                div_cycles++;
                if (dut.ex_commit) begin
                    if (div_cycles != 4)
                        $fatal(1, "division took %0d enabled cycles", div_cycles);
                    div_cycles = 0;
                    completed++;
                end
            end
            if (ecall_out && !stall) begin
                @(posedge clk);
                #1;
                if (completed != 2 || interrupts != 1 || !injected || !injected_final ||
                    dut.rf[3] != 14 || dut.rf[4] != 15 || dut.rf[5] != 2 ||
                    dut.rf[12] != 1 || dut.u_csr.minstret_q != 64'd12)
                    $fatal(1, "incorrect result: completed=%0d irq=%0d x3=%0d x4=%0d x5=%0d x12=%0d minstret=%0d",
                           completed, interrupts, dut.rf[3], dut.rf[4], dut.rf[5], dut.rf[12], dut.u_csr.minstret_q);
                break;
            end
        end
        if (cycles == 300) $fatal(1, "divider test timed out");

        @(negedge clk);
        rst_n = 0;
        irq_sw = 0;
        stall = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        injected = 0;
        clear_irq = 0;
        interrupts = 0;
        completed = 0;
        for (cycles = 0; cycles < 300; cycles++) begin
            @(negedge clk);
            if (clear_irq) begin
                irq_sw = 0;
                clear_irq = 0;
            end
            if (!injected && dut.if_ex_valid && dut.if_ex.pc == 32'd28) begin
                irq_sw = 1;
                injected = 1;
            end
            #1;
            if (dut.ex_irq) begin
                interrupts++;
                if (dut.if_ex.pc != 32'd28 || dut.div_active || dut.pipeline_hold)
                    $fatal(1, "interrupt before division was not taken precisely");
                clear_irq = 1;
            end
            if (dut.is_div && dut.ex_commit && !dut.ex_trap) completed++;
            if (ecall_out) begin
                @(posedge clk);
                #1;
                if (interrupts != 1 || completed != 2 || dut.rf[3] != 14 ||
                    dut.rf[4] != 15 || dut.rf[5] != 2 || dut.rf[12] != 1 ||
                    dut.u_csr.minstret_q != 64'd12)
                    $fatal(1, "interrupt-before-division result incorrect");
                $display("PASS divider: 4 cycles, reset, stalls, forwarding and interrupts");
                $finish;
            end
        end
        $fatal(1, "interrupt-before-division test timed out");
    end
endmodule
