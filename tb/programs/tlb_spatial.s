# tlb_spatial.s — SPATIAL locality: 16-word array inside a SINGLE 1 KB page (0x0800..0x0840).
# Expected TLB behaviour (4 entries, 1 KB pages, identity mapping):
#   Init loop: 16 stores -> 1 cold miss (P2) + 15 hits
#   Sum loop : 16 loads  -> 16 hits
#   Final sw :  1 store  ->  1 hit
#   Total    : 33 accesses = 32 hits + 1 miss (97.0% hit rate), 4 TLB stall cycles.
    li   x1, 0x0800         # base = 0x0800 (page 2, VPN 2)
    addi x2, x0, 16         # n = 16
    addi x3, x0, 0          # i = 0
init:
    addi x4, x3, 1          # val = i + 1
    sw   x4, 0(x1)
    addi x1, x1, 4
    addi x3, x3, 1
    bne  x3, x2, init

    li   x1, 0x0800         # x1 = 0x0800
    addi x3, x0, 0          # i = 0
    addi x5, x0, 0          # sum = 0
sum:
    lw   x4, 0(x1)
    add  x5, x5, x4
    addi x1, x1, 4
    addi x3, x3, 1
    bne  x3, x2, sum

    sw   x5, 0(x1)          # mem[0x0840] = 136 (still in page 2)
    ebreak
