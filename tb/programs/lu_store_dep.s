# load followed by store: loaded value as store DATA, then as store BASE address
    addi x1, x0, 16
    addi x2, x0, 77
    sw   x2, 0(x0)
    sw   x1, 4(x0)
    nop
    nop
    nop
    lw   x3, 0(x0)
    sw   x3, 8(x0)
    lw   x4, 4(x0)
    sw   x2, 0(x4)
    nop
    nop
    nop
    lw   x5, 0(x4)
    nop
    nop
    nop
    ebreak
