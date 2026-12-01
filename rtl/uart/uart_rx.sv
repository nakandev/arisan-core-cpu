// UART 受信器 (8N1)。1ビット期間 = bauddiv + 1 クロック、ビット中央でサンプリング
module uart_rx (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [15:0] bauddiv,
    input  logic        rxd,
    output logic        rx_valid,     // 1サイクルのパルス
    output logic [7:0]  rx_data,
    output logic        rx_frame_err  // rx_valid と同時に出力 (ストップビットが 0)
);

    typedef enum logic [1:0] {S_IDLE, S_START, S_DATA, S_STOP} state_t;
    state_t state;

    logic        rxd_s1, rxd_s2;
    logic [15:0] baud_cnt;
    logic [2:0]  bit_idx;
    logic [7:0]  shifter;

    wire [15:0] half = {1'b0, bauddiv[15:1]};

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rxd_s1 <= 1'b1;
            rxd_s2 <= 1'b1;
        end else begin
            rxd_s1 <= rxd;
            rxd_s2 <= rxd_s1;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state        <= S_IDLE;
            baud_cnt     <= 16'd0;
            bit_idx      <= 3'd0;
            shifter      <= 8'd0;
            rx_valid     <= 1'b0;
            rx_data      <= 8'd0;
            rx_frame_err <= 1'b0;
        end else begin
            rx_valid <= 1'b0;
            case (state)
                S_IDLE: begin
                    baud_cnt <= 16'd0;
                    if (!rxd_s2) state <= S_START;
                end
                S_START: begin // スタートビット中央で再確認
                    if (baud_cnt == half) begin
                        baud_cnt <= 16'd0;
                        bit_idx  <= 3'd0;
                        state    <= rxd_s2 ? S_IDLE : S_DATA;
                    end else begin
                        baud_cnt <= baud_cnt + 1'b1;
                    end
                end
                S_DATA: begin
                    if (baud_cnt == bauddiv) begin
                        baud_cnt <= 16'd0;
                        shifter  <= {rxd_s2, shifter[7:1]}; // LSB first
                        bit_idx  <= bit_idx + 1'b1;
                        if (bit_idx == 3'd7) state <= S_STOP;
                    end else begin
                        baud_cnt <= baud_cnt + 1'b1;
                    end
                end
                S_STOP: begin
                    if (baud_cnt == bauddiv) begin
                        baud_cnt     <= 16'd0;
                        rx_valid     <= 1'b1;
                        rx_data      <= shifter;
                        rx_frame_err <= !rxd_s2;
                        state        <= S_IDLE;
                    end else begin
                        baud_cnt <= baud_cnt + 1'b1;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
