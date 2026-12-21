# cache_spatial.s — SPATIAL locality: sum a 16-word array (64 bytes = 4 cache lines).
# Expected load behaviour (16 B lines): 16 loads = 4 misses + 12 hits (75% hit rate).
# The 16 stores that fill the array miss (no-write-allocate) and do not count as loads.
    addi x1, x0, 0x200      # base address
    addi x2, x0, 16         # n
    addi x3, x0, 0          # i
init:
    addi x4, x3, 1          # value = i + 1
    sw   x4, 0(x1)
    addi x1, x1, 4
    addi x3, x3, 1
    bne  x3, x2, init
    addi x1, x0, 0x200
    addi x3, x0, 0
    addi x5, x0, 0          # sum
sum:
    lw   x4, 0(x1)
    add  x5, x5, x4
    addi x1, x1, 4
    addi x3, x3, 1
    bne  x3, x2, sum
    sw   x5, 0x100(x0)      # mem[0x100] = 136
    ebreak
