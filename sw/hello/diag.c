// 割り込みが入らない原因を切り分けるための診断プログラム
//   make -C sw/hello clean && make -C sw/hello MAIN=diag.c
#include "uart.h"
#include "csr.h"

static volatile uint32_t irq_count;
static volatile uint32_t last_cause;

void __attribute__((interrupt("machine"), aligned(4))) trap_handler(void)
{
    last_cause = csr_read(mcause);
    irq_count++;
    while (UART_STATUS & UART_ST_RX_VALID) {
        (void)UART_RXDATA;
    }
}

static void print_kv(const char *k, uint32_t v)
{
    uart_puts(k);
    uart_put_hex32(v);
    uart_puts("\r\n");
}

int main(void)
{
    uart_puts("DIAG start\r\n");

    csr_write(mtvec, (uint32_t)trap_handler);
    UART_CTRL = UART_CTRL_RX_IRQ_EN;
    csr_set(mie, MIE_MEIE);
    csr_set(mstatus, MSTATUS_MIE);

    print_kv("handler=", (uint32_t)trap_handler);
    print_kv("mtvec  =", csr_read(mtvec));
    print_kv("mstatus=", csr_read(mstatus));
    print_kv("mie    =", csr_read(mie));
    print_kv("ctrl   =", UART_CTRL);
    uart_puts("press a key\r\n");

    uint32_t seen = 0;
    for (;;) {
        uint32_t st = UART_STATUS;
        if (st & UART_ST_RX_VALID) {
            // 割り込みが機能していればここに来る前に ISR が受信データを取り出す
            uart_puts("POLLED rx (IRQ not taken)\r\n");
            print_kv(" status =", st);
            print_kv(" mstatus=", csr_read(mstatus));
            print_kv(" mie    =", csr_read(mie));
            print_kv(" mip    =", csr_read(mip));
            print_kv(" irqcnt =", irq_count);
            (void)UART_RXDATA;
        }
        if (irq_count != seen) {
            seen = irq_count;
            uart_puts("IRQ taken\r\n");
            print_kv(" cause  =", last_cause);
            print_kv(" irqcnt =", seen);
        }
    }
    return 0;
}
