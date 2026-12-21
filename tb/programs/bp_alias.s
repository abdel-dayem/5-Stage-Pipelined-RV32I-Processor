# bp_alias.s: beq (A) and bne (B) are exactly 64 words (0x100) apart -> same BHT/BTB index, different tag.
# Stresses BTB overwrite/thrash inside the full pipeline; result checked vs golden_model.py
addi x1,x0,0
addi x2,x0,10
addi x5,x0,0
loopA:
addi x1,x1,1
andi x4,x1,1
beq x4,x0,skipA
addi x5,x5,1
skipA:
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
nop
bne x1,x2,loopA
sw x5,4(x0)
ebreak
