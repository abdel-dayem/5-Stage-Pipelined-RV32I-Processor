# cache_conflict.s — CONFLICT misses: 0x400 and 0x500 map to the same set
# (16 sets x 16 B = 256 B -> addresses 256 B apart collide). They evict each other.
# Direct-mapped expectation: 32 loads = 32 misses (0% hit rate).
# This is the worst case; a 2-way cache would hit here.
    addi x1, x0, 0x400
    addi x4, x0, 5
    sw   x4, 0(x1)
    addi x4, x0, 7
    sw   x4, 256(x1)
    addi x6, x0, 16
    addi x5, x0, 0
ping:
    lw   x2, 0(x1)          # line A
    lw   x3, 256(x1)        # line B  (same set -> evicts A)
    add  x5, x5, x2
    add  x5, x5, x3
    addi x6, x6, -1
    bne  x6, x0, ping
    sw   x5, 0x108(x0)      # mem[0x108] = 16 * 12 = 192
    ebreak
