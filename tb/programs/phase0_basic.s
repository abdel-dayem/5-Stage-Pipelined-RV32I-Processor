# phase0_basic.s - hazard free smoke test
    addi x1, x0, 5
    addi x2, x0, 10
    addi x3, x0, -3
    lui  x4, 0x12345000
    nop
    nop
    nop
    add  x5, x1, x2
    sub  x6, x2, x1
    xor  x7, x1, x3
    or   x8, x1, x2
    nop
    nop
    nop
    and  x9,  x2, x3
    slli x10, x1, 2
    ori  x11, x4, 0x123
    slt  x12, x3, x1
    nop
    nop
    nop
    sw   x5, 0(x0)
    sw   x6, 4(x0)
    sw   x4, 8(x0)
    nop
    nop
    nop
    lw   x13, 0(x0)
    lw   x14, 4(x0)
    lw   x15, 8(x0)
    nop
    nop
    nop
    add  x16, x13, x14
    sub  x17, x15, x4
    nop
    nop
    nop
    sw   x16, 12(x0)
    sw   x17, 16(x0)
    nop
    nop
    nop
    lw   x18, 12(x0)
    nop
    nop
    nop
    ebreak
