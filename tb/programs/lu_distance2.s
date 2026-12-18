# load, one independent instruction, then use: must NOT need an extra stall
    addi x1, x0, 5
    sw   x1, 0(x0)
    nop
    nop
    nop
    lw   x3, 0(x0)
    addi x6, x0, 1
    add  x4, x3, x6
    nop
    nop
    nop
    ebreak
