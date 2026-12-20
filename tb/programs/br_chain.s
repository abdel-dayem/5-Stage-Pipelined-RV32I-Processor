# Back-to-back branches, wrong-path branches in a shadow, branch->branch, jal->branch.
    addi x1, x0, 1
    addi x2, x0, 1
    beq  x1, x2, b2
    beq  x1, x2, wrong
    bne  x0, x1, wrong
b2: beq  x1, x2, b3
    addi x10, x0, 1
b3: bne  x1, x2, wrong
    beq  x1, x2, b4
    addi x10, x0, 2
b4: jal  x5, b5
    addi x10, x0, 3
b5: bne  x5, x0, b6
    addi x10, x0, 4
b6: addi x11, x0, 9
    sw   x11, 0(x0)
    ebreak
wrong:
    addi x31, x0, 99
    ebreak
