# Fault with a taken branch/jal directly behind it: MEM trap beats EX redirect
# Handler at 0x100 (instr #64). Run with TRAP_VECTOR=0x100.
    addi x1, x0, 1
    auipc x29, 0
    addi  x29, x29, 12
    ecall
    beq  x1, x1, tgt1
    addi x10, x0, 111
tgt1:
    auipc x29, 0
    addi  x29, x29, 12
    .word 0x00000000
    jal  x7, tgt2
    addi x10, x0, 112
tgt2:
    auipc x29, 0
    addi  x29, x29, 12
    lw   x9, 1(x0)
    bne  x1, x0, tgt3
    addi x10, x0, 113
tgt3:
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
