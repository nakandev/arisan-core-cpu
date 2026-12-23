.section .text
.globl _start
_start:
    addi x1, x0, 10      # x1 = 10
    addi x2, x0, 20      # x2 = 20
    add  x4, x1, x2      # x4 = 30
    mul  x5, x1, x2      # x5 = 200
    addi x6, x0, 200
    bne  x5, x6, fail
    div  x5, x2, x1      # x5 = 2
    addi x6, x0, 2
    bne  x5, x6, fail
    rem  x5, x2, x1      # x5 = 0
    bne  x5, x0, fail
    csrrs x5, misa, x0
    srli x5, x5, 12
    andi x5, x5, 1       # misa.M must be set
    beq  x5, x0, fail
    addi x10, x0, -7
    addi x11, x0, 3
    div  x12, x10, x11
    addi x13, x0, -2
    bne  x12, x13, fail
    rem  x12, x10, x11
    addi x13, x0, -1
    bne  x12, x13, fail
    divu x12, x10, x11
    lui  x13, 0x55555
    addi x13, x13, 0x553
    bne  x12, x13, fail
    remu x12, x10, x11
    addi x13, x0, 0
    bne  x12, x13, fail
    mulh   x12, x10, x11
    addi x13, x0, -1
    bne  x12, x13, fail
    mulhsu x12, x10, x11
    bne  x12, x13, fail
    mulhu x12, x10, x11
    addi x13, x0, 2
    bne  x12, x13, fail
    sw   x4, 0(x0)       # mem[0..3] = 30
    lw   x5, 0(x0)       # x5 = 30
    divu x6, x5, x1      # load-to-divider forwarding
    addi x7, x0, 3
    bne  x6, x7, fail
    bne  x4, x5, fail    # 一致しなければ fail へ
    addi x3, x0, 1       # gp(x3) = 1 (PASS)
    ecall
fail:
    addi x3, x0, 2       # gp(x3) = 2 (FAIL)
    ecall
