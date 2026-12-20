    addi x1, x0, 0
    addi x2, x0, 40
    addi x3, x0, 0
loop:
    addi x1, x1, 1
    add  x3, x3, x1
    bne  x1, x2, loop
    sw   x3, 4(x0)
    ebreak
