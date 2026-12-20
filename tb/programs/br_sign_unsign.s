# Signed vs unsigned compare on identical operands, equality edge, INT_MIN/INT_MAX.
    addi x1, x0, -1
    addi x2, x0, 1
    addi x10, x0, 0
    blt  x1, x2, a1
    addi x10, x10, 1
a1: bltu x1, x2, a2
    addi x10, x10, 2
a2: bge  x1, x2, a3
    addi x10, x10, 4
a3: bgeu x1, x2, a4
    addi x10, x10, 8
a4: addi x3, x0, 1
    bge  x2, x3, e1
    addi x10, x10, 16
e1: bgeu x2, x3, e2
    addi x10, x10, 32
e2: blt  x2, x3, e3
    addi x10, x10, 64
e3: lui  x4, 0x80000000
    lui  x5, 0x80000000
    addi x5, x5, -1
    blt  x4, x5, m1
    addi x10, x10, 128
m1: bltu x4, x5, m2
    addi x10, x10, 256
m2: sw   x10, 8(x0)
    ebreak
