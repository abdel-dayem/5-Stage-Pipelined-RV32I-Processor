# Faulting load + dependent: no garbage forwarded, x5 stays 21
# Handler at 0x100 (instr #64). Run with TRAP_VECTOR=0x100.
    addi x5, x0, 21
    auipc x29, 0
    addi  x29, x29, 12
    lw   x5, 1(x0)
    add  x6, x5, x5
    sw   x6, 0(x0)
    sw   x30, 4(x0)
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
    nop
    nop
    nop
    nop
    nop
    nop
handler:
    addi x30, x30, 1
    jalr x0, x29, 0
