# tlb_temporal.s — TEMPORAL locality: 4 distinct 1 KB pages looped 8 times.
# Working set (4 pages) fits exactly inside the 4-entry TLB.
# Offsets are staggered (+0x10) so they do not conflict in the direct-mapped cache.
#   P1 = 0x0400 (VPN 1, cache set 0)
#   P2 = 0x0810 (VPN 2, cache set 1)
#   P3 = 0x0C20 (VPN 3, cache set 2)
#   P4 = 0x1030 (VPN 4, cache set 3)
# Expected TLB behaviour:
#   Init :  4 stores -> 4 cold misses
#   Loop : 32 loads  -> 32 hits (0 evictions)
#   Final:  1 store  ->  1 hit
#   Total: 37 accesses = 33 hits + 4 misses (89.2% hit rate), 16 TLB stall cycles.
    li   x1, 0x0400
    li   x2, 0x0810
    li   x3, 0x0C20
    li   x4, 0x1030

    addi x8, x0, 11
    sw   x8, 0(x1)          # cold miss P1
    addi x8, x0, 22
    sw   x8, 0(x2)          # cold miss P2
    addi x8, x0, 33
    sw   x8, 0(x3)          # cold miss P3
    addi x8, x0, 44
    sw   x8, 0(x4)          # cold miss P4

    addi x6, x0, 8          # repeat count
    addi x5, x0, 0          # sum
loop:
    lw   x9,  0(x1)         # back-to-back TLB hits
    lw   x10, 0(x2)
    lw   x11, 0(x3)
    lw   x12, 0(x4)
    add  x5, x5, x9
    add  x5, x5, x10
    add  x5, x5, x11
    add  x5, x5, x12
    addi x6, x6, -1
    bne  x6, x0, loop

    sw   x5, 4(x1)          # mem[0x0404] = 8 * 110 = 880 (TLB hit P1)
    ebreak
