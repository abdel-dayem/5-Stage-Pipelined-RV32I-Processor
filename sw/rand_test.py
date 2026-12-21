#!/usr/bin/env python3
"""
rand_test.py — Random RV32I program fuzzer (RTL vs golden_model.py).

Generates random but always-terminating programs (ALU ops, loads/stores with
aligned addresses, forward branches, bounded nested loops, JAL, JALR) and runs
each one through sw/run_test.py, which diffs the RTL retirement trace against
the golden model.

Run from the repo root (after `make build`):
    python3 sw/rand_test.py --count 200
    python3 sw/rand_test.py --count 200 --sim obj_dir_static/Vtb_core   # static predictor
    python3 sw/rand_test.py --seed 42 --keep                           # reproduce one program

A failing program is kept in tb/programs/rand_fail_<seed>.s
"""
import argparse
import os
import random
import subprocess
import sys

DATA_REGS = [f"x{i}" for i in range(1, 13)]     # x1..x12 : random data
BASE = 0x400                                    # data region 0x400..0x47F
BR_OPS = ["beq", "bne", "blt", "bge", "bltu", "bgeu"]
R_OPS = ["add", "sub", "and", "or", "xor", "sll", "srl", "sra", "slt", "sltu"]
I_OPS = ["addi", "andi", "ori", "xori", "slti", "sltiu"]


class Gen:
    def __init__(self, rng):
        self.r = rng
        self.lines = []
        self.lab = 0

    def new_label(self):
        self.lab += 1
        return f"L{self.lab}"

    def reg(self):
        return self.r.choice(DATA_REGS)

    def simple(self):
        k = self.r.random()
        r = self.r
        if k < 0.30:
            return f"    {r.choice(R_OPS)} {self.reg()}, {self.reg()}, {self.reg()}"
        if k < 0.50:
            return f"    {r.choice(I_OPS)} {self.reg()}, {self.reg()}, {r.randint(-2048, 2047)}"
        if k < 0.58:
            return f"    {r.choice(['slli', 'srli', 'srai'])} {self.reg()}, {self.reg()}, {r.randint(0, 31)}"
        if k < 0.78:   # loads
            op, align = r.choice([("lw", 4), ("lh", 2), ("lhu", 2), ("lb", 1), ("lbu", 1)])
            off = BASE + r.randrange(0, 0x80, align)
            return f"    {op} {self.reg()}, {off}(x0)"
        # stores
        op, align = r.choice([("sw", 4), ("sh", 2), ("sb", 1)])
        off = BASE + r.randrange(0, 0x80, align)
        if op == "sw":
            return f"    sw {self.reg()}, {off}(x0)"
        # golden_model.py crashes (OverflowError) on sb/sh when the register value
        # does not fit in the store size, so mask the value into x15 first.
        mask = 255 if op == "sb" else 2047
        return f"    andi x15, {self.reg()}, {mask}\n    {op} x15, {off}(x0)"

    def block(self, n, depth, loop_reg):
        """Emit ~n items. Forward-branch labels are always placed inside this block."""
        pending = []   # (label, items_remaining)
        for _ in range(n):
            k = self.r.random()
            if k < 0.22:                                   # forward branch
                lab = self.new_label()
                self.lines.append(f"    {self.r.choice(BR_OPS)} {self.reg()}, {self.reg()}, {lab}")
                pending.append([lab, self.r.randint(1, 4)])
            elif k < 0.27:                                 # forward JAL
                lab = self.new_label()
                link = self.r.choice(["x0", "x13"])
                self.lines.append(f"    jal {link}, {lab}")
                pending.append([lab, self.r.randint(1, 3)])
            elif k < 0.31:                                 # JALR skipping one instr
                self.lines.append("    auipc x14, 0")
                self.lines.append("    addi x14, x14, 12")
                self.lines.append(f"    jalr {self.r.choice(['x0', 'x13'])}, x14, 4")
                self.lines.append(f"    addi {self.reg()}, {self.reg()}, 99")   # skipped
            elif k < 0.40 and depth < 2:                   # bounded loop
                reg = "x30" if depth == 0 else "x29"
                lab = self.new_label()
                self.lines.append(f"    addi {reg}, x0, {self.r.randint(2, 7)}")
                self.lines.append(f"{lab}:")
                self.block(self.r.randint(2, 6), depth + 1, reg)
                self.lines.append(f"    addi {reg}, {reg}, -1")
                self.lines.append(f"    bne {reg}, x0, {lab}")
            else:
                self.lines.append(self.simple())
            # count down pending labels
            for p in pending[:]:
                p[1] -= 1
                if p[1] <= 0:
                    self.lines.append(f"{p[0]}:")
                    pending.remove(p)
        for lab, _ in pending:
            self.lines.append(f"{lab}:")
            self.lines.append("    nop")

    def program(self):
        for i, reg in enumerate(DATA_REGS):
            self.lines.append(f"    addi {reg}, x0, {self.r.randint(-50, 50)}")
        self.block(self.r.randint(15, 40), 0, None)
        self.lines.append("    ebreak")
        return "\n".join(self.lines) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--count", type=int, default=100)
    ap.add_argument("--seed", type=int, default=None, help="run exactly this seed")
    ap.add_argument("--sim", default="obj_dir/Vtb_core")
    ap.add_argument("--max-cycles", type=int, default=6000)
    ap.add_argument("--keep", action="store_true")
    args = ap.parse_args()

    seeds = [args.seed] if args.seed is not None else list(range(1, args.count + 1))
    failed = []
    for s in seeds:
        src = Gen(random.Random(s)).program()
        path = "tb/programs/rand_tmp.s"
        with open(path, "w") as f:
            f.write(src)
        res = subprocess.run(
            [sys.executable, "sw/run_test.py", path, "--sim", args.sim,
             "--max-cycles", str(args.max_cycles)],
            capture_output=True, text=True)
        ok = res.returncode == 0 and "PASS" in res.stdout
        if not ok:
            failed.append(s)
            keep = f"tb/programs/rand_fail_{s}.s"
            with open(keep, "w") as f:
                f.write(src)
            print(f"seed {s}: FAIL -> {keep}")
            print((res.stdout + res.stderr)[-600:])
    for p in ("tb/programs/rand_tmp.s", "tb/programs/rand_tmp.hex"):
        if os.path.exists(p) and not args.keep:
            os.remove(p)
    print(f"rand_test: {len(seeds) - len(failed)}/{len(seeds)} passed" +
          (f"  FAILED seeds: {failed}" if failed else ""))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
