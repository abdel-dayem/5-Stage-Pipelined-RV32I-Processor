# Person 6 — 2–3 Minute Demo Script (TLB + Bonus)

> Keep this separate from the report. Total target time: **2:30–2:55**.

---

## Before Recording
1. Build and run once so `tlb_dump.vcd` and `dump.vcd` are ready:
   - `make tlb_unit` (generates `tlb_dump.vcd`)
   - `python3 sw/run_test.py tb/programs/tlb_spatial.s --sim obj_dir/Vtb_core --max-cycles 20000` (generates `dump.vcd`)
2. Open two terminals or split view: one for commands, one for GTKWave.

---

## Timed Script

### 0:00 – 0:25 | Intro & Architecture
"Hi, I'm `[Your Name]`, and I implemented **Person 6's part**: the Phase 3 **TLB**, its pipeline integration, locality benchmarks, and the bonus assertions and functional coverage.

Our TLB in `rtl/tlb.sv` is **fully associative** with **4 entries** (configurable 4 to 8), **FIFO replacement**, and a **hardware single-level page table walker** taking **4 cycles** per miss. For the full processor we use **1 KB pages** (`PAGE_BITS=10`) instead of 4 KB because data memory is only 16 KB — 4 KB pages would give only 4 pages total, so a 4-entry TLB would never evict. With 1 KB pages there are 16 pages, so capacity evictions actually happen."

### 0:25 – 0:55 | Standalone Unit Test (`make tlb_unit`)
Run:
```bash
make tlb_unit
```
Say:
"First, the standalone unit test checks reset, cold miss with exact 4-cycle walk latency, same-cycle hits, non-identity mapping (`VPN 0x123 → PPN 0x007`), offset preservation, FIFO eviction order — proving hitting the oldest entry does *not* refresh its position — permission bits, downstream backpressure, and both `PAGE_BITS=10`, `PAGE_BITS=12`, and `ENTRIES=8`. All checks pass with zero errors."

### 0:55 – 1:30 | Pipeline Integration & Comparison (`make tlb_compare`)
Run:
```bash
make tlb_compare
```
Point to the `TLBSTATS` lines and say:
"In `mem_stage.sv`, the TLB translates `alu_result` before the cache. If the TLB misses, `cache_req_valid` stays `0` so the cache sees nothing until translation completes. Using `downstream_ready`, every load and store is counted *exactly once* — even across a cache miss or refill replay.

On `tlb_spatial.s` (33 accesses in one 1 KB page), we get **32 hits and 1 miss (97.0%)** — only **4 TLB stall cycles** versus **132** in `always_walk`, keeping CPI at **2.16** vs **2.92**. On `tlb_temporal.s` (4 pages fitting in 4 entries), we hit **89.2%**. And on `tlb_thrash.s` (5 pages cycling through 4 FIFO entries), we drop to **0.0%**, matching `always_walk` at 144 stall cycles — the classic capacity thrashing case."

### 1:30 – 2:15 | GTKWave Walkthrough (`tlb_dump.vcd` or `dump.vcd`)
Show these two windows:
- **(a) TLB Hit** (same cycle, zero stall): show `tlb_hit = 1`, `tlb_ready = 1`, `paddr` updating immediately with the same page offset as `vaddr`, `mem_stall = 0` (when cache hits).
- **(b) TLB Miss → Walk → Refill → Replay**: show `req_valid = 1`, `tlb_hit = 0`, `tlb_ready = 0`, `cache_req_valid = 0`, `mem_stall = 1`, `state_q` transitioning `S_IDLE → S_WALK → S_IDLE`, `walk_cnt_q` stepping `0 → 1 → 2`, `valid_arr` / `vpn_arr` / `ppn_arr` refilling, `replay_q` pulsing `1` for one cycle as `tlb_hit` and `tlb_ready` return to `1` without incrementing `hit_cnt`.

### 2:15 – 2:45 | Bonus Assertions & Coverage (`make tlb_cov`)
Run:
```bash
make tlb_cov
```
Say:
"For the bonus, I added four Verilator assertions in `rtl/tlb.sv`: **A12** (no duplicate valid VPNs), **A13** (hit implies a valid matching entry), **A14** (page offset preserved), and **A15** (walk counter never exceeds its bound). Each assertion was proven to fire using temporary fault injection. Finally, all **12 `cov_tlb_*` functional cover points** hit **100%** (12/12) across the unit test and our four benchmarks, with every regression test still passing."

---

## GTKWave Signal Checklist

### Full-System (`dump.vcd`, under `TOP.tb_core.dut.mem_stage_inst`)
1. `clk`, `rst_n`
2. `req_valid`, `mem_stall`, `tlb_stall`, `cache_req_valid`
3. `alu_result` (virtual address), `paddr` (physical address)
4. `g_tlb.tlb_inst.state_q`
5. `g_tlb.tlb_inst.walk_cnt_q`
6. `g_tlb.tlb_inst.tlb_hit`, `g_tlb.tlb_inst.tlb_ready`
7. `g_tlb.tlb_inst.replay_q`, `g_tlb.tlb_inst.counted_q`
8. `g_tlb.tlb_inst.fifo_ptr_q`
9. `g_tlb.tlb_inst.hit_cnt`, `g_tlb.tlb_inst.miss_cnt`
10. `g_tlb.tlb_inst.valid_arr[0..3]`, `vpn_arr[0..3]`, `ppn_arr[0..3]`
11. `g_cache.cache_inst.req_valid`, `g_cache.cache_inst.resp_ready` (proves cache sees nothing during walk!)

### Standalone Unit Test (`tlb_dump.vcd`, under `TOP.tb_tlb.u_p10`)
- `clk`, `rst_n`, `req_valid`, `req_we`, `vaddr`, `paddr`, `downstream_ready`
- `tlb_hit`, `tlb_ready`, `state_q`, `walk_cnt_q`, `replay_q`, `counted_q`, `fifo_ptr_q`
- `resp_perm`, `perm_ok`, `hit_cnt`, `miss_cnt`
- `valid_arr[0..3]`, `vpn_arr[0..3]`, `ppn_arr[0..3]`
