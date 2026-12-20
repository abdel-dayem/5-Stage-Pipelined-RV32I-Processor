# Misaligned stores trap and must NOT modify memory
# Handler at 0x100 (instr #64). Run with TRAP_VECTOR=0x100.
    addi x5, x0, -1
    sw   x5, 16(x0)
    lui  x6, 0x12345000
    addi x6, x6, 1656
    auipc x29, 0
    addi  x29, x29, 12
    sw   x6, 18(x0)
    auipc x29, 0
    addi  x29, x29, 12
    sw   x6, 17(x0)
    auipc x29, 0
    addi  x29, x29, 12
    sh   x6, 17(x0)
    auipc x29, 0
    addi  x29, x29, 12
    sh   x6, 19(x0)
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
handler:
    addi x30, x30, 1
    jalr x0, x29, 0
