# ============================================================
# fwd_exmem.s — Person 2: EX/MEM -> EX forwarding (rs1, rs2, both, chain)
# ============================================================
    addi x1, x0, 5        # x1 = 5
    addi x2, x1, 3        # EX/MEM -> rs1: x2 = 8
    add  x3, x1, x2       # EX/MEM -> rs2, MEM/WB -> rs1: x3 = 13
    add  x4, x3, x3       # EX/MEM -> BOTH rs1 & rs2: x4 = 26
    sub  x5, x4, x3       # EX/MEM -> rs1, MEM/WB -> rs2: x5 = 13
    xor  x6, x5, x4       # EX/MEM -> rs1, MEM/WB -> rs2: x6 = 23 (0x17)
    or   x7, x6, x5       # EX/MEM -> rs1, MEM/WB -> rs2: x7 = 31 (0x1F)
    and  x8, x7, x6       # EX/MEM -> rs1, MEM/WB -> rs2: x8 = 23 (0x17)
    ebreak
