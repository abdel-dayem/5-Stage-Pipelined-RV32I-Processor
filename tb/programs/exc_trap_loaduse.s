# Trap coincides with a load-use stall; lw/add re-execute after resume
# Handler at 0x100 (instr #64). Run with TRAP_VECTOR=0x100.
    addi x1, x0, 77
    sw   x1, 0(x0)
    auipc x29, 0
    addi  x29, x29, 12
    ecall
    lw   x3, 0(x0)
    add  x4, x3, x3
    sw   x4, 4(x0)
    sw   x30, 8(x0)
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
handler:
    addi x30, x30, 1
    jalr x0, x29, 0
