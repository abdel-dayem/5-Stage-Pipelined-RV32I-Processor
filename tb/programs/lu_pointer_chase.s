# dependent load chain: each load's address comes from the previous load
    addi x1, x0, 4
    addi x2, x0, 8
    addi x3, x0, 99
    sw   x1, 0(x0)
    sw   x2, 4(x0)
    sw   x3, 8(x0)
    nop
    nop
    nop
    lw   x4, 0(x0)
    lw   x5, 0(x4)
    lw   x6, 0(x5)
    add  x7, x6, x6
    nop
    nop
    nop
    ebreak
