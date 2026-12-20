# Misaligned loads trap; x9 must stay 119
# Handler at 0x100 (instr #64). Run with TRAP_VECTOR=0x100.
    addi x9, x0, 119
    auipc x29, 0
    addi  x29, x29, 12
    lw   x9, 1(x0)
    auipc x29, 0
    addi  x29, x29, 12
    lw   x9, 2(x0)
    auipc x29, 0
    addi  x29, x29, 12
    lw   x9, 3(x0)
    auipc x29, 0
    addi  x29, x29, 12
    lh   x9, 1(x0)
    auipc x29, 0
    addi  x29, x29, 12
    lhu  x9, 3(x0)
    nop
    sw   x9, 4(x0)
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
