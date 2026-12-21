# cache_subword.s — byte/half stores and loads through the cache, on a store HIT.
# (A sb/sh value must fit its size: golden_model.py crashes otherwise.)
    addi x1, x0, 0x600
    addi x9, x0, 77
    sw   x9, 0(x1)          # store miss -> memory only
    lw   x2, 0(x1)          # load miss -> line is now cached
    addi x3, x0, 240        # 0xF0
    sb   x3, 1(x1)          # store HIT: byte lane 1
    lw   x4, 0(x1)          # word with the new byte
    lb   x5, 1(x1)          # sign-extended  -> 0xFFFFFFF0
    lbu  x6, 1(x1)          # zero-extended  -> 0x000000F0
    addi x7, x0, 1
    slli x7, x7, 15         # 0x8000
    sh   x7, 2(x1)          # store HIT: upper halfword
    lh   x8, 2(x1)          # -> 0xFFFF8000
    lhu  x10, 2(x1)         # -> 0x00008000
    lw   x11, 0(x1)
    sb   x3, 4(x1)          # store MISS (next line word of the same line? 0x604 is in the line)
    lb   x12, 4(x1)
    lbu  x13, 4(x1)
    addi x14, x0, 255
    sb   x14, 0x2f(x1)      # store MISS on a not-yet-cached line (no allocate)
    lbu  x15, 0x2f(x1)      # load miss -> sees the byte that went to memory
    ebreak
