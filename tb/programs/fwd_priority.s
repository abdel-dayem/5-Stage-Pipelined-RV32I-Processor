# ============================================================
# fwd_priority.s — Person 2: Double hazard (EX/MEM must beat MEM/WB)
# ============================================================
    addi x1, x0, 10       # older write to x1 = 10
    addi x1, x0, 20       # newer write to x1 = 20
    addi x2, x1, 5        # double hazard on rs1 -> must use 20 -> x2 = 25
    addi x3, x0, 100      # older write to x3 = 100
    addi x3, x0, 40       # newer write to x3 = 40
    sub  x4, x2, x3       # double hazard on rs2 -> must use 40 -> x4 = -15
    addi x5, x0, 1        # older write to x5 = 1
    addi x5, x0, 7        # newer write to x5 = 7
    add  x6, x5, x5       # double hazard on BOTH rs1 & rs2 -> must use 7+7 = 14
    addi x7, x0, 3        # x7 = 3
    addi x7, x7, 4        # EX/MEM -> rs1: x7 = 7
    addi x7, x7, 8        # double hazard on rs1 (7 vs 3) -> x7 = 15
    addi x8, x7, 1        # double hazard on rs1 (15 vs 7) -> x8 = 16
    ebreak
