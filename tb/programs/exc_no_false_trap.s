# Legal byte/half/word accesses must NOT trap (x30 stays 0)
# Handler at 0x100 (instr #64). Run with TRAP_VECTOR=0x100.
    addi x1, x0, 100
    sw   x1, 16(x0)
    sb   x1, 21(x0)
    sb   x1, 23(x0)
    sh   x1, 26(x0)
    sh   x1, 30(x0)
    lb   x3, 21(x0)
    lbu  x4, 23(x0)
    lh   x5, 26(x0)
    lhu  x6, 30(x0)
    lw   x7, 16(x0)
    lw   x8, 20(x0)
    sw   x30, 0(x0)
    ebreak
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
handler:
    addi x30, x30, 1
    jalr x0, x29, 0
