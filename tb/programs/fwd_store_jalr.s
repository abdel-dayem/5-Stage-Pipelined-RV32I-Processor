# ============================================================
# fwd_store_jalr.s — Person 2: Forwarding into sw (addr & data) and jalr
# ============================================================
    addi x1, x0, 16       # 0x00: base addr = 16
    addi x2, x0, 42       # 0x04: data = 42 (0x2A)
    sw   x2, 0(x1)        # 0x08: rs1=x1 (MEM/WB), rs2=x2 (EX/MEM) -> mem[16]=42
    addi x3, x2, 8        # 0x0C: x3 = 50 (0x32)
    addi x4, x1, 4        # 0x10: x4 = 20
    sw   x3, 0(x4)        # 0x14: rs1=x4 (EX/MEM), rs2=x3 (MEM/WB) -> mem[20]=50
    lw   x5, 0(x1)        # 0x18: x5 = 42
    lw   x6, 0(x4)        # 0x1C: x6 = 50
    add  x7, x5, x6       # 0x20: 1-cycle stall + MEM/WB fwd on x6 -> x7 = 92
    addi x8, x0, 0x30     # 0x24: jump target = 0x30
    jalr x9, x8, 0        # 0x28: EX/MEM fwd -> rs1 (x8=0x30), x9 = 0x2C
    addi x10, x0, 99      # 0x2C: flushed (must NOT execute)
    addi x11, x9, 4       # 0x30: x11 = 0x30
    ebreak                # 0x34: halt
