#include "uart.h"

int main(void)
{
    uart_puts("Hello, Arisan!\r\n");
    uart_put_hex32(0x12345678u);
    uart_puts("\r\n");

    // 受信した文字をそのまま返すエコー
    for (;;) {
        uart_putc((char)uart_getc());
    }
    return 0;
}
