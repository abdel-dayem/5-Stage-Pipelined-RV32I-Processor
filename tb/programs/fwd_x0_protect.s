# ============================================================
# fwd_x0_protect.s — Person 2: x0 must never be forwarded
# ============================================================
    addi x1, x0, 42       # x1 = 42
    addi x2, x0, 7        # x2 = 7
    addi x0, x1, 99       # attempts to write 141 to x0
    add  x3, x0, x1       # rs1=x0 (EX/MEM targets x0) -> must read 0 -> x3 = 42
    sub  x4, x1, x0       # rs2=x0 (MEM/WB targets x0) -> must read 0 -> x4 = 42
    add  x0, x1, x2       # attempts to write 49 to x0
    add  x0, x1, x1       # attempts to write 84 to x0 (both EX/MEM & MEM/WB target x0)
    add  x5, x0, x0       # rs1=x0, rs2=x0 -> must read 0+0 = 0
    lui  x0, 0x12345000   # attempts to write 0x12345000 to x0
    or   x6, x0, x2       # rs1=x0 -> must read 0 -> x6 = 7
    ebreak
