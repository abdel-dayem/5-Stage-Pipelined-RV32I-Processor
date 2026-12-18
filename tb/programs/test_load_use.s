# test_load_use.s - load use hazard directed test (Person 1)
    addi x1, x0, 7
    addi x2, x0, 9
    sw   x1, 0(x0)
    sw   x2, 4(x0)
    nop
    nop
    nop
    lw   x3, 0(x0)
    add  x4, x3, x2
    lw   x5, 4(x0)
    sub  x6, x1, x5
    lw   x7, 0(x0)
    sw   x7, 8(x0)
    lw   x0, 0(x0)
    add  x8, x0, x1
    nop
    nop
    nop
    ebreak
