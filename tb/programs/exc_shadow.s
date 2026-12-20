# Exception inside branch shadow: wrong-path faults are flushed, x30 stays 0
# Handler at 0x100 (instr #64). Run with TRAP_VECTOR=0x100.
    addi x1, x0, 1
    addi x5, x0, -1
    sw   x5, 16(x0)
    beq  x1, x1, L1
    ecall
    .word 0x00000000
L1:
    beq  x1, x1, L2
    sw   x1, 18(x0)
    lw   x9, 1(x0)
L2:
    jal  x0, L3
    ecall
    ecall
L3:
    bne  x1, x0, L4
    .word 0x00000000
    lw   x9, 3(x0)
L4:
    lw   x7, 16(x0)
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
