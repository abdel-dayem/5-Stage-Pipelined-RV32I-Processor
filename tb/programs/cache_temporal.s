# cache_temporal.s — TEMPORAL locality: read the same 4 words (one line) 8 times.
# Expected: 32 loads = 1 miss + 31 hits (96.9% hit rate).
    addi x1, x0, 0x300
    addi x4, x0, 11
    sw   x4, 0(x1)
    addi x4, x0, 22
    sw   x4, 4(x1)
    addi x4, x0, 33
    sw   x4, 8(x1)
    addi x4, x0, 44
    sw   x4, 12(x1)
    addi x6, x0, 8          # repeat count
    addi x5, x0, 0          # sum
again:
    lw   x2, 0(x1)
    lw   x3, 4(x1)
    lw   x4, 8(x1)
    lw   x7, 12(x1)
    add  x5, x5, x2
    add  x5, x5, x3
    add  x5, x5, x4
    add  x5, x5, x7
    addi x6, x6, -1
    bne  x6, x0, again
    sw   x5, 0x104(x0)      # mem[0x104] = 8 * 110 = 880
    ebreak
