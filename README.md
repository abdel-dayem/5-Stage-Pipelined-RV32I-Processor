# 5-Stage Pipelined RV32I Processor

**Course:** EECG341 · Advanced Processor Architecture (Cairo University — Faculty of Engineering, EECE Department)  
**ISA:** RV32I · **Toolchain:** SystemVerilog + Verilator 5.032 (`--assert -Wall --coverage`) + Python 3 + GTKWave  
**Video Folder:** https://drive.google.com/drive/folders/1rUbDo3YpFVzxSoZs6cuxsqb3cFJ6ZKpA?usp=drive_link

This repository contains the complete implementation and verification suite for a **5-stage in-order pipelined RV32I processor** covering **Phases 0–3** and all **Bonus** verification tracks (assertions and functional coverage).

---

## 1. Team Members & Contributions

| Role | Full Name | Sec. | Student ID | Primary Contribution(s) |
| :---: | :--- | :---: | :---: | :--- |
| **Person 1** | ملك تميم محمد محمود عرفة | 4 | `91240775` | Phase 0 + Phase 1: Baseline datapath check (`phase0_basic.s`), load-use hazard detection & 1-cycle stall (`rtl/hazard_unit.sv`), 5 directed load-use tests |
| **Person 2** | طه هشام الدين طه محمد علي | 2 | `9230495` | Phase 1 + Bonus: Full EX/MEM & MEM/WB forwarding with priority & `x0` protection, 5 directed forwarding tests, forwarding assertions (`A1–A5`) & hazard coverage (`16/16`) |
| **Person 3** | يحيي محمد شعبان عبدالهادي | 4 | `91240856` | Phase 2 + Bonus: RV32I branches (`BEQ–BGEU`), precise exceptions, pipeline flush & trap redirect (`0x100`), exceptions & branches coverage (`24/24`) |
| **Person 4** | يوسف ابراهيم شعبان عبدالسلام | 4 | `91240862` | Phase 2 + Bonus: 64-entry 2-bit saturating BHT + direct-mapped BTB, dynamic prediction integration, static vs. dynamic CPI analysis & predictor coverage |
| **Person 5** | محمود عبدالدايم رمضان | 3 | `91240712` | Phase 3 + Bonus: 256-B direct-mapped write-through Data Cache, `slow_mem.sv`, hit-rate/CPI analysis, cache & stall assertions (`C1–C6`, `A7–A11`) & cache coverage (`23/23`) |
| **Person 6** | محمد جمال جمعة السيد | 3 | `91240645` | Phase 3 + Bonus: Fully-associative TLB, hardware single-level page table walk, hit-rate/CPI analysis, TLB assertions (`A12–A15`) & TLB coverage (`12/12`) |

---

## 2. Implemented Architecture Summary

* **Phase 0 (Baseline Verification):** Hazard-free 48-instruction smoke test (`tb/programs/phase0_basic.s`, 23 retirements) verified against `sw/golden_model.py`.
* **Phase 1 (Hazards & Forwarding):** 1-cycle load-use stall and full EX/MEM & MEM/WB data forwarding with strict `EX/MEM > MEM/WB` priority and hardwired `x0` protection (`rtl/hazard_unit.sv`).
* **Phase 2 (Branches, Exceptions & Dynamic Branch Prediction):**
  * All six RV32I conditional branches (`BEQ/BNE/BLT/BGE/BLTU/BGEU`) resolved in EX (`rtl/id_stage.sv`, `rtl/ex_stage.sv`).
  * Precise MEM-stage exception detection (`ECALL`, illegal instruction, misaligned load/store) and EX misaligned jump-target redirect to `TRAP_VECTOR = 0x100` (`rtl/core_top.sv`).
  * 64-entry 2-bit saturating-counter BHT + 64-entry direct-mapped BTB (`rtl/branch_predictor.sv`, configurable via `ENABLE_DYNAMIC_BP`).
* **Phase 3 (Memory Hierarchy):**
  * 256-byte direct-mapped, write-through, no-write-allocate Data Cache (`16 sets x 16 B`, `rtl/cache.sv`) backed by configurable-latency `rtl/slow_mem.sv` (`MEM_LATENCY = 8`, `MEM_BURST = 1`).
  * Fully-associative TLB (`4` entries in pipeline, parameterizable `4–8`, `PAGE_BITS = 10`, FIFO replacement) with 4-cycle hardware single-level page table walk (`rtl/tlb.sv`) integrated ahead of the cache in `rtl/mem_stage.sv`.
* **Bonus (Assertions & Functional Coverage):**
  * **20 active Verilator `--assert` invariants** (`A1–A5` forwarding, `C1–C6` cache, `A7–A11` coherence & pipeline stalls, `A12–A15` TLB).
  * **84/84 functional cover points hit (100.0%)** across hazards (`16/16`), exceptions & branches (`24/24`), branch predictor (`9/9` bins), cache (`23/23`), and TLB (`12/12`).

---

## 3. Repository Layout

```text
.
├── rtl/
│   ├── rv32i_pkg.sv          # Shared enums and ctrl_t struct
│   ├── regfile.sv            # 32x32 register file (with WB-to-ID bypass)
│   ├── alu.sv                # 32-bit RV32I ALU
│   ├── imem.sv, dmem.sv      # Instruction and backing data memories
│   ├── if_stage.sv           # Fetch stage + dynamic BP next-PC arbitration
│   ├── id_stage.sv           # Decode + ImmGen (incl. RV32I branches & illegal check)
│   ├── ex_stage.sv           # Execute + forwarding muxes + branch comparator
│   ├── mem_stage.sv          # Memory stage integrating TLB, Data Cache, slow_mem & A7
│   ├── wb_stage.sv           # Writeback stage
│   ├── hazard_unit.sv        # Load-use stall + EX/MEM & MEM/WB forwarding
│   ├── branch_predictor.sv   # 64-entry 2-bit BHT + direct-mapped BTB + BP coverage bins
│   ├── slow_mem.sv           # Realistic latency + sequential burst memory wrapper
│   ├── cache.sv              # Direct-mapped write-through Data Cache + assertions/coverage
│   ├── tlb.sv                # Fully-associative TLB + hardware page walker + assertions/coverage
│   └── core_top.sv           # Top-level 5-stage pipeline + traps + A1-A5, A8-A11 + cov_haz/cov_exc
├── tb/
│   ├── tb_core.sv            # Full-core self-checking harness (STATS, MEMSTATS, TLBSTATS, VCD)
│   ├── tb_bp.sv              # Standalone Branch Predictor unit testbench (T1-T11)
│   ├── tb_cache.sv           # Standalone Cache unit testbench (directed + 30,000 random ops)
│   ├── tb_tlb.sv             # Standalone TLB unit testbench (non-identity mappings, 4/8 entries)
│   ├── bp_main.cpp           # C++ coverage harness for make bp_unit
│   ├── cov_main.cpp          # C++ coverage harness for make hazard_cov / exc_cov / cache_cov / tlb_cov
│   └── programs/             # 41 directed RV32I assembly tests (.s / .hex)
├── sw/
│   ├── asm.py                # Standalone RV32I assembler (.s -> .hex)
│   ├── golden_model.py       # Reference RV32I simulator
│   ├── run_test.py           # Assemble + simulate + golden-model diff runner
│   ├── regress.sh            # Full 41-test regression runner
│   ├── rand_test.py          # Random terminating RV32I program fuzzer
│   └── cov_report.py         # Verilator coverage aggregator (--module, --prefix, --strict)
├── Makefile                  # Build, regression, comparison, unit test & coverage targets
└── README.md
```

---

## 4. Quick Verification Commands

### Environment Setup (WSL Ubuntu / Linux)
```bash
sudo apt update && sudo apt install -y verilator build-essential make git python3 gtkwave
```

### Build, Full Regression & Benchmarks
| Goal | Command | Expected Verified Output |
| :--- | :--- | :--- |
| Build & run full regression (all 41 tests) | `make build && bash sw/regress.sh` | `regress: 41 passed, 0 failed` |
| Run a single program (+ `dump.vcd`) | `make test PROGRAM=tb/programs/phase0_basic.s` | `PASS` (23 retirements) |
| Run an exception test (`TRAP_VECTOR=0x100`) | `make test PROGRAM=tb/programs/exc_vs_branch.s TRAP_VECTOR=0x100` | `PASS` |
| Static vs. Dynamic Branch Predictor CPI | `make bp_compare` | All 4 benchmarks `PASS` |
| Ideal vs. No-Cache vs. Cache CPI & Hit Rate | `make mem_compare` | All 5 benchmarks `PASS` |
| Ideal vs. Always-Walk vs. TLB CPI & Hit Rate | `make tlb_compare` | All 4 traces `PASS` |
| Clean all build, coverage & VCD artifacts | `make clean` | Clean working directory |

### Standalone Unit Tests & Bonus Coverage
| Verification Target | Command | Expected Verified Output |
| :--- | :--- | :--- |
| Branch Predictor unit test + coverage | `make bp_unit` | `PASS (0 errors)`, `9/9` bins, `89.0%` line/toggle |
| Data Cache unit test | `make cache_unit` | `tb_cache: PASS` |
| TLB unit test | `make tlb_unit` | `tb_tlb: PASS (0 errors)` |
| Hazard functional coverage | `make hazard_cov` | `16/16 cover points hit (100.0%)` |
| Exceptions & Branches functional coverage | `make exc_cov` | `24/24 cover points hit (100.0%)` |
| Data Cache functional coverage | `make cache_cov` | `23/23 cover points hit (100.0%)` |
| TLB functional coverage | `make tlb_cov` | `12/12 cover points hit (100.0%)` |
