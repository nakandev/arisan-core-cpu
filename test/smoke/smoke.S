.section .text
.globl _start
_start:
    addi x1, x0, 10      # x1 = 10
    addi x2, x0, 20      # x2 = 20
    add  x4, x1, x2      # x4 = 30
    sw   x4, 0(x0)       # mem[0..3] = 30
    lw   x5, 0(x0)       # x5 = 30
    bne  x4, x5, fail    # 一致しなければ fail へ
    addi x3, x0, 1       # gp(x3) = 1 (PASS)
    ecall
fail:
    addi x3, x0, 2       # gp(x3) = 2 (FAIL)
    ecall
