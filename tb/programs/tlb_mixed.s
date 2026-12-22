# tlb_mixed.s — Mixed access pattern exercising:
#   cold misses, back-to-back misses, store hits, load hits,
#   back-to-back hits, FIFO capacity evictions (6 pages > 4 entries),
#   and temporal reuse after eviction.
# All addresses < 0x4000; offsets staggered across cache sets 0..5.
#   P1=0x0400, P2=0x0810, P3=0x0C20, P4=0x1030, P5=0x1440, P6=0x1850
    li   x1, 0x0400
    li   x2, 0x0810
    li   x3, 0x0C20
    li   x4, 0x1030
    li   x7, 0x1440
    li   x8, 0x1850

    addi x9, x0, 10
    sw   x9, 0(x1)          # miss (cold P1)
    addi x9, x0, 20
    sw   x9, 4(x1)          # store HIT (P1)
    lw   x10, 0(x1)         # load HIT (P1)
    lw   x11, 4(x1)         # back-to-back load HIT (P1)
    add  x5, x10, x11

    lw   x10, 0(x2)         # miss (cold P2)
    lw   x11, 0(x3)         # back-to-back miss (cold P3)
    lw   x12, 0(x4)         # back-to-back miss (cold P4) -> TLB full

    add  x5, x0, x0
    sw   x9, 0(x7)          # miss (evict P1, insert P5)
    sw   x9, 0(x8)          # miss (evict P2, insert P6)

    addi x6, x0, 4          # reuse working set {P3, P4, P5, P6} (all hit!)
reuse:
    lw   x10, 0(x3)         # hit (P3)
    lw   x11, 0(x4)         # b2b hit (P4)
    lw   x12, 0(x7)         # b2b hit (P5)
    lw   x13, 0(x8)         # b2b hit (P6)
    add  x5, x5, x10
    add  x5, x5, x11
    add  x5, x5, x12
    add  x5, x5, x13
    addi x6, x6, -1
    bne  x6, x0, reuse

    sw   x5, 4(x3)          # store HIT (P3)
    sw   x5, 8(x1)          # miss (P1 evicted -> evicts P3)
    ebreak
