# tlb_thrash.s — CAPACITY thrashing: 5 distinct 1 KB pages looped 6 times.
# With a 4-entry FIFO TLB, cycling through 5 pages evicts the next needed page
# on every single access (100% miss rate).
# Offsets are staggered (+0x10) so cache sets 0..4 do not conflict.
#   P1 = 0x0400, P2 = 0x0810, P3 = 0x0C20, P4 = 0x1030, P5 = 0x1440
# Expected TLB behaviour:
#   Init :  5 stores ->  5 misses (P5 evicts P1)
#   Loop : 30 loads  -> 30 misses (every load evicts the oldest entry)
#   Final:  1 store  ->  1 miss (P1 was evicted by P5)
#   Total: 36 accesses = 0 hits + 36 misses (0.0% hit rate), 144 TLB stall cycles.
    li   x1, 0x0400
    li   x2, 0x0810
    li   x3, 0x0C20
    li   x4, 0x1030
    li   x7, 0x1440

    addi x8, x0, 1
    sw   x8, 0(x1)          # miss 1: fill P1
    addi x8, x0, 2
    sw   x8, 0(x2)          # miss 2: fill P2
    addi x8, x0, 3
    sw   x8, 0(x3)          # miss 3: fill P3
    addi x8, x0, 4
    sw   x8, 0(x4)          # miss 4: fill P4
    addi x8, x0, 5
    sw   x8, 0(x7)          # miss 5: evict P1, insert P5

    addi x6, x0, 6          # repeat count
    addi x5, x0, 0          # sum
loop:
    lw   x9,  0(x1)         # miss -> evict P2
    lw   x10, 0(x2)         # miss -> evict P3
    lw   x11, 0(x3)         # miss -> evict P4
    lw   x12, 0(x4)         # miss -> evict P5
    lw   x13, 0(x7)         # miss -> evict P1
    add  x5, x5, x9
    add  x5, x5, x10
    add  x5, x5, x11
    add  x5, x5, x12
    add  x5, x5, x13
    addi x6, x6, -1
    bne  x6, x0, loop

    sw   x5, 4(x1)          # miss -> P1 evicted by P5 (mem[0x0404] = 90)
    ebreak
