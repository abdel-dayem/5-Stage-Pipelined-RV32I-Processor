# Load-use stall feeding a branch (rs1 side, rs2 side, adjacent loads).
    addi x1, x0, 42
    sw   x1, 0(x0)
    addi x2, x0, 42
    lw   x3, 0(x0)
    beq  x3, x2, hit1
    addi x10, x0, 1
    addi x10, x0, 2
hit1:
    lw   x4, 0(x0)
    bne  x2, x4, bad
    addi x11, x0, 5
    lw   x5, 0(x0)
    lw   x6, 0(x0)
    bne  x5, x6, bad
    addi x12, x0, 6
    sw   x12, 4(x0)
    ebreak
bad:
    addi x31, x0, 99
    ebreak
