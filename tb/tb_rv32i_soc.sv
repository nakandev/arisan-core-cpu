`timescale 1ns / 1ps

// rv32i_soc のシステムテスト: sw/hello を実行し UART の出力とエコーを検証する
module tb_rv32i_soc #(
    parameter string INIT_FILE = "hello.hex"
);

    localparam int CLK_HZ   = 30_000_000;
    localparam int BAUD     = 115200;
    localparam int BIT_CLKS = (CLK_HZ + BAUD / 2) / BAUD;

    logic clk;
    logic rst_n;
    logic uart_rxd;
    logic uart_txd;
    logic ecall_out;

    initial clk = 1'b0;
    always #16.667 clk = ~clk;

    rv32i_soc #(
        .CLK_HZ    (CLK_HZ),
        .BAUD      (BAUD),
        .INIT_FILE (INIT_FILE)
    ) u_dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .uart_rxd  (uart_rxd),
        .uart_txd  (uart_txd),
        .ecall_out (ecall_out),
        .dbg       ()
    );

    // --- 送信モニタ ---
    string rx_text = "";

    initial begin
        byte d;
        wait (rst_n === 1'b1);
        forever begin
            @(negedge uart_txd);
            repeat (BIT_CLKS / 2) @(negedge clk);
            for (int i = 0; i < 8; i++) begin
                repeat (BIT_CLKS) @(negedge clk);
                d[i] = uart_txd;
            end
            repeat (BIT_CLKS) @(negedge clk);
            if (uart_txd !== 1'b1) $fatal(1, "[FAIL] stop bit error");
            rx_text = {rx_text, string'(d)};
        end
    end

    // --- 受信ドライバ ---
    task automatic send_serial(input byte data);
        uart_rxd = 1'b0;
        repeat (BIT_CLKS) @(posedge clk);
        for (int i = 0; i < 8; i++) begin
            uart_rxd = data[i];
            repeat (BIT_CLKS) @(posedge clk);
        end
        uart_rxd = 1'b1;
        repeat (BIT_CLKS) @(posedge clk);
    endtask

    task automatic wait_text(input string expect_text, input int timeout_clks);
        int n = 0;
        while (rx_text.len() < expect_text.len() && n < timeout_clks) begin
            @(posedge clk);
            n++;
        end
        if (rx_text != expect_text) $fatal(1, "[FAIL] expected \"%s\" but got \"%s\"", expect_text, rx_text);
        $display("-> [SUCCESS] UART 出力: \"%s\"", expect_text);
        rx_text = "";
    endtask

    initial begin
        rst_n    = 1'b0;
        uart_rxd = 1'b1;
        repeat (8) @(posedge clk);
        #1 rst_n = 1'b1;

        $display("[INFO] バナー出力");
        wait_text("Hello, Arisan!\r\n0x12345678\r\n", 200_000);

        $display("[INFO] エコー");
        // wfi ループで待機中の CPU に割り込みが入るケース
        repeat (20_003) @(posedge clk);
        send_serial("A");
        wait_text("A", BIT_CLKS * 40);
        send_serial("z");
        send_serial("\n");
        wait_text("z\n", BIT_CLKS * 40);

        $display("[INFO] 全シナリオ PASS");
        $finish;
    end

    initial begin
        #100_000_000;
        $fatal(1, "[FAIL] timeout");
    end

endmodule
