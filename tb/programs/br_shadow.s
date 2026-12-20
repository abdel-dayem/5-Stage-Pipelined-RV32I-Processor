# Wrong-path store and EBREAK in a taken-branch shadow must not take effect.
    addi x1, x0, 7
    sw   x1, 8(x0)
    addi x2, x0, 1
    addi x3, x0, 99
    beq  x2, x2, ok
    sw   x3, 8(x0)
    ebreak
ok: lw   x4, 8(x0)
    addi x5, x0, 3
    bne  x5, x0, ok2
    ebreak
    ebreak
ok2:
    sw   x4, 12(x0)
    ebreak
