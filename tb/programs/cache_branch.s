# cache_branch.s — a branch is in EX while the load/store right in front of it is
# stalled in MEM waiting for memory. Checks that:
#   * a misprediction found during the stall is NOT acted on until the stall ends,
#   * the wrong path (addi x9/x10) never retires,
#   * the predictor is updated once per branch, not once per stall cycle.
    addi x1, x0, 0x700
    addi x4, x0, 9
    sw   x4, 0(x1)          # store: stalls in MEM (no write buffer)
    beq  x0, x0, t1         # taken, cold BTB -> mispredicted while the sw is stalled
    addi x9, x0, 111        # wrong path
t1:
    lw   x2, 0(x1)          # load miss: stalls in MEM
    bne  x1, x0, t2         # taken, independent of the load -> mispredicted during the stall
    addi x10, x0, 222       # wrong path
t2:
    addi x6, x0, 6
loop:
    addi x6, x6, -1
    sw   x6, 4(x1)          # every iteration stalls
    bne  x6, x0, loop       # in EX while the sw is stalled; mispredicts at first and at exit
    lw   x5, 4(x1)          # 0
    add  x7, x2, x5         # 9
    sw   x7, 8(x1)
    ebreak
