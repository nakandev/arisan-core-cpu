// UART 送信器 (8N1)。1ビット期間 = bauddiv + 1 クロック
module uart_tx (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [15:0] bauddiv,
    input  logic        tx_valid,   // 送信データあり
    input  logic [7:0]  tx_data,
    output logic        tx_ready,   // 1サイクルのパルス: tx_data を取り込んだ
    output logic        busy,
    output logic        txd
);

    logic [9:0]  shifter;   // {stop, data[7:0], start}
    logic [3:0]  bit_cnt;
    logic [15:0] baud_cnt;

    assign tx_ready = !busy && tx_valid;
    assign txd      = busy ? shifter[0] : 1'b1;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy     <= 1'b0;
            shifter  <= 10'h3FF;
            bit_cnt  <= 4'd0;
            baud_cnt <= 16'd0;
        end else if (!busy) begin
            if (tx_valid) begin
                busy     <= 1'b1;
                shifter  <= {1'b1, tx_data, 1'b0};
                bit_cnt  <= 4'd0;
                baud_cnt <= 16'd0;
            end
        end else if (baud_cnt == bauddiv) begin
            baud_cnt <= 16'd0;
            if (bit_cnt == 4'd9) begin
                busy <= 1'b0;
            end else begin
                shifter <= {1'b1, shifter[9:1]};
                bit_cnt <= bit_cnt + 1'b1;
            end
        end else begin
            baud_cnt <= baud_cnt + 1'b1;
        end
    end

endmodule
