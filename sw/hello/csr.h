#ifndef CSR_H
#define CSR_H

#include <stdint.h>

#define MSTATUS_MIE (1u << 3)
#define MIE_MEIE    (1u << 11)
#define MCAUSE_IRQ  (1u << 31)

#define csr_read(csr) ({ uint32_t _v; __asm__ volatile ("csrr %0, " #csr : "=r"(_v)); _v; })
#define csr_write(csr, val) __asm__ volatile ("csrw " #csr ", %0" :: "r"((uint32_t)(val)))
#define csr_set(csr, val)   __asm__ volatile ("csrs " #csr ", %0" :: "r"((uint32_t)(val)))
#define csr_clear(csr, val) __asm__ volatile ("csrc " #csr ", %0" :: "r"((uint32_t)(val)))

#endif
