    addi x1, x0, 0
    addi x2, x0, 5
    addi x5, x0, 0
outer:
    addi x3, x0, 0
    addi x4, x0, 6
inner:
    addi x3, x3, 1
    addi x5, x5, 1
    bne  x3, x4, inner
    addi x1, x1, 1
    bne  x1, x2, outer
    sw   x5, 4(x0)
    ebreak
