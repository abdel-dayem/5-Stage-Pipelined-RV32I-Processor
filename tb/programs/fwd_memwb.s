# ============================================================
# fwd_memwb.s — Person 2: MEM/WB -> EX forwarding & mixed forwarding
# ============================================================
    addi x1, x0, 10       # x1 = 10
    addi x2, x0, 20       # x2 = 20 (independent)
    addi x3, x1, 5        # MEM/WB -> rs1: x3 = 15
    addi x4, x0, 7        # x4 = 7  (independent)
    sub  x5, x2, x3       # MEM/WB -> rs2: x5 = 5
    addi x6, x0, 100      # x6 = 100 (independent)
    add  x7, x5, x5       # MEM/WB -> BOTH rs1 & rs2: x7 = 10
    addi x8, x0, 3        # x8 = 3
    sub  x9, x7, x8       # MIXED: MEM/WB -> rs1 (10), EX/MEM -> rs2 (3) => 7
    add  x10, x9, x8      # MIXED: EX/MEM -> rs1 (7), MEM/WB -> rs2 (3) => 10
    ebreak
