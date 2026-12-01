#include "uart.h"

void uart_putc(char c)
{
    while (UART_STATUS & UART_ST_TX_FULL) {
    }
    UART_TXDATA = (uint32_t)(uint8_t)c;
}

int uart_getc(void)
{
    while (!(UART_STATUS & UART_ST_RX_VALID)) {
    }
    return (int)(UART_RXDATA & 0xFFu);
}

void uart_puts(const char *s)
{
    while (*s) {
        uart_putc(*s++);
    }
}

void uart_put_hex32(uint32_t v)
{
    static const char digits[] = "0123456789ABCDEF";
    uart_puts("0x");
    for (int i = 28; i >= 0; i -= 4) {
        uart_putc(digits[(v >> i) & 0xFu]);
    }
}
