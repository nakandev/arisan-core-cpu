#ifndef UART_H
#define UART_H

#include <stdint.h>

#define UART_BASE     0x10000000u
#define UART_TXDATA   (*(volatile uint32_t *)(UART_BASE + 0x00))
#define UART_RXDATA   (*(volatile uint32_t *)(UART_BASE + 0x04))
#define UART_STATUS   (*(volatile uint32_t *)(UART_BASE + 0x08))
#define UART_CTRL     (*(volatile uint32_t *)(UART_BASE + 0x0C))
#define UART_BAUDDIV  (*(volatile uint32_t *)(UART_BASE + 0x10))

#define UART_ST_TX_FULL   (1u << 0)
#define UART_ST_TX_IDLE   (1u << 1)
#define UART_ST_RX_VALID  (1u << 2)

#define UART_CTRL_TX_IRQ_EN (1u << 0)
#define UART_CTRL_RX_IRQ_EN (1u << 1)

void uart_putc(char c);
int  uart_getc(void);
void uart_puts(const char *s);
void uart_put_hex32(uint32_t v);

#endif
