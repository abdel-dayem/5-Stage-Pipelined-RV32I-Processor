# load result used ONLY as rs2 (sub x1 - loaded)
    addi x1, x0, 100
    addi x2, x0, 33
    sw   x2, 0(x0)
    nop
    nop
    nop
    lw   x3, 0(x0)
    sub  x4, x1, x3
    lw   x5, 0(x0)
    xor  x6, x1, x5
    nop
    nop
    nop
    ebreak
