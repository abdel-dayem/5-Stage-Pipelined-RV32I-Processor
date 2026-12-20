# 5 illegal-instruction kinds, each traps once
# Handler at 0x100 (instr #64). Run with TRAP_VECTOR=0x100.
    addi x1, x0, 1
    auipc x29, 0
    addi  x29, x29, 12
    .word 0x00000000
    auipc x29, 0
    addi  x29, x29, 12
    .word 0x023100B3
    auipc x29, 0
    addi  x29, x29, 12
    .word 0x00002063
    auipc x29, 0
    addi  x29, x29, 12
    .word 0x00003063
    auipc x29, 0
    addi  x29, x29, 12
    .word 0x10500073
    addi x2, x0, 2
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
handler:
    addi x30, x30, 1
    jalr x0, x29, 0
