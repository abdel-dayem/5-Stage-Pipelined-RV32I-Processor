# All six branches TAKEN; two wrong-path writes after each must be flushed.
    addi x1, x0, 5
    addi x2, x0, 5
    beq  x1, x2, t_beq
    addi x10, x0, 111
    addi x10, x0, 112
t_beq:
    addi x3, x0, 1
    addi x4, x0, 6
    bne  x1, x4, t_bne
    addi x10, x0, 113
    addi x10, x0, 114
t_bne:
    addi x5, x0, -1
    addi x6, x0, 1
    blt  x5, x6, t_blt
    addi x10, x0, 115
    addi x10, x0, 116
t_blt:
    bge  x6, x5, t_bge
    addi x10, x0, 117
    addi x10, x0, 118
t_bge:
    bltu x6, x5, t_bltu
    addi x10, x0, 119
    addi x10, x0, 120
t_bltu:
    bgeu x5, x6, t_bgeu
    addi x10, x0, 121
    addi x10, x0, 122
t_bgeu:
    addi x7, x0, 7
    sw   x7, 0(x0)
    ebreak
