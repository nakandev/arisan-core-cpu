#include "uart.h"
#include "csr.h"

// 例外発生時: 原因を UART に出力して停止する
static void fatal_trap(uint32_t cause)
{
    uart_puts("\r\nTRAP mcause=");
    uart_put_hex32(cause);
    uart_puts(" mepc=");
    uart_put_hex32(csr_read(mepc));
    uart_puts(" mtval=");
    uart_put_hex32(csr_read(mtval));
    uart_puts("\r\n");
    for (;;) {
    }
}

// M-mode トラップハンドラ (レジスタの退避/復帰と mret はコンパイラが生成)
void __attribute__((interrupt("machine"), aligned(4))) trap_handler(void)
{
    uint32_t cause = csr_read(mcause);

    if (cause == (MCAUSE_IRQ | 11u)) {
        // 外部割り込み: UART 受信データをすべて取り出してエコー
        while (UART_STATUS & UART_ST_RX_VALID) {
            uart_putc((char)(UART_RXDATA & 0xFFu));
        }
    } else {
        fatal_trap(cause);
    }
}

int main(void)
{
    uart_puts("Hello, Arisan!\r\n");
    uart_put_hex32(0x12345678u);
    uart_puts("\r\n");

    // UART 受信割り込みを有効化し、以降のエコーは割り込みハンドラで行う
    csr_write(mtvec, (uint32_t)trap_handler);
    UART_CTRL = UART_CTRL_RX_IRQ_EN;
    csr_set(mie, MIE_MEIE);
    csr_set(mstatus, MSTATUS_MIE);

    for (;;) {
        __asm__ volatile ("wfi");
    }
    return 0;
}
