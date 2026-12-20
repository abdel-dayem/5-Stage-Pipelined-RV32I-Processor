# All six branches NOT taken; fall-through instructions must retire.
    addi x1, x0, 5
    addi x2, x0, 6
    beq  x1, x2, bad
    addi x10, x0, 1
    bne  x1, x1, bad
    addi x10, x0, 2
    addi x3, x0, -1
    blt  x1, x3, bad
    addi x10, x0, 3
    bge  x3, x1, bad
    addi x10, x0, 4
    bltu x3, x1, bad
    addi x10, x0, 5
    bgeu x1, x3, bad
    addi x10, x0, 6
    sw   x10, 4(x0)
    ebreak
bad:
    addi x31, x0, 99
    ebreak
