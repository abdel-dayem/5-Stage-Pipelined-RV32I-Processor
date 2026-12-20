# Misaligned taken branch/JAL/JALR target traps; not-taken does not
# Handler at 0x100 (instr #64). Run with TRAP_VECTOR=0x100.
    addi x1, x0, 1
    bne  x1, x1, 6
    auipc x29, 0
    addi  x29, x29, 12
    beq  x1, x1, 6
    addi x10, x0, 1
    auipc x29, 0
    addi  x29, x29, 12
    jal  x7, 6
    addi x10, x0, 2
    auipc x6, 0
    addi x6, x6, 6
    auipc x29, 0
    addi  x29, x29, 12
    jalr x8, x6, 0
    addi x10, x0, 3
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
handler:
    addi x30, x30, 1
    jalr x0, x29, 0
