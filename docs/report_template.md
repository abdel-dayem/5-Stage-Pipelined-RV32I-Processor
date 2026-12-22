# RV32I Pipelined Processor — Final Project Report

---

## Cover Page

* **Course:** [EECG341] Advanced Processor Architecture (Cairo University — Faculty of Engineering - EECE Department)
* **Project:** 5-Stage Pipelined RV32I Processor 
* **Group Name:** `[Insert Group Name]`
* **Demo Video Link:** `[Insert Google Drive / Unlisted YouTube Link — Ensure View Access Is Enabled]`

### Group Members & Contributions

| # | Full Name | Student ID | Primary Contribution(s) |
| :---: | :--- | :--- | :--- |
| 1 | | | |
| 2 | | | |
| 3 | | | |
| 4 | | | |
| 5 | | | |
| 6 | | | |

---

## 0. Phase 0: Baseline Hazard-Free Datapath Verification

### 0.1 Test Program Design (`tb/programs/phase0_basic.s`)
* Explain the instructions included in your Phase 0 program (ALU ops, `lui`, `sw`, `lw`, `ebreak`) and how you ensured there were no data hazards, control hazards, or exceptions.

### 0.2 Verification Results & Waveforms
* Confirm that `make test PROGRAM=tb/programs/phase0_basic.s` passed on the unmodified starter RTL, and include a waveform screenshot (`dump.vcd`) tracing one instruction moving cleanly through `IF → ID → EX → MEM → WB`.

### 0.3 Explicit AI Usage (Phase 0)
* **Tool(s) Used:** (e.g., Claude, Gemini, ChatGPT)
* **Prompts / Questions Asked:**
* **AI Output Summary:**
* **Verification & Corrections:** Explain what you checked against Verilator waveforms or `sw/golden_model.py`, and anything you adjusted or corrected.

---

## 1. Phase 1: Pipeline Hazards, Forwarding & Load-Use Stalling

### 1.1 Design Summary
* Briefly describe your `rtl/hazard_unit.sv` forwarding priority (`EX/MEM` vs. `MEM/WB`), `x0` handling, and load-use stall/bubble insertion.

### 1.2 Verification Testbenches & Test Cases
| Test File (`.s`) | Target Hazard / Scenario | Expected Result | Status (PASS/FAIL) |
| :--- | :--- | :--- | :---: |
| `tb/programs/sample_hazards.s` | Baseline RAW + load-use | Matches `golden_model.py` | |
| `tb/programs/...` | | | |

* Include key waveform screenshots (`dump.vcd`) demonstrating forwarding muxes (`fwd_a_sel`, `fwd_b_sel`) and load-use stalling (`stall_if`, `stall_id`, `bubble_ex`).

### 1.3 Explicit AI Usage (Phase 1)
* **Tool(s) Used:**
* **Prompts / Questions Asked:**
* **AI Output Summary:**
* **Verification & Corrections:** Explain what you checked against Verilator waveforms or the RV32I spec, and any bugs/inaccuracies you corrected or rejected.

---

## 2. Phase 2: Exceptions & Branch Prediction

### 2.1 Design Summary
* **Exceptions:** Explain how illegal instructions, `ECALL`, and misaligned memory accesses trigger precise pipeline flushes and PC redirect to your handler address.
* **Branch Predictor:** Describe your `rtl/branch_predictor.sv` architecture (BHT size, 2-bit saturating counter FSM, BTB structure, and misprediction recovery).

### 2.2 Verification Testbenches, Test Cases & CPI Comparison
| Test File (`.s`) | Target Scenario (Branch / Exception / Shadow) | Expected Behavior | Status (PASS/FAIL) |
| :--- | :--- | :--- | :---: |
| `tb/programs/sample_branch.s` | Loop branch (`BNE`) | `mem[4] == 15` | |
| `tb/programs/...` | Exception inside branch shadow | No wrong-path retirement | |

**Static (Always Not-Taken) vs. Dynamic (2-Bit Predictor) Comparison:**

| Benchmark | Predictor Type | Total Cycles | Retired Instrs | CPI | Misprediction Rate (%) |
| :--- | :--- | :---: | :---: | :---: | :---: |
| | Static Not-Taken | | | | |
| | Dynamic 2-Bit + BTB | | | | |

### 2.3 Explicit AI Usage (Phase 2)
* **Tool(s) Used:**
* **Prompts / Questions Asked:** (e.g., corner-case exception-in-branch-shadow scenarios)
* **AI Output Summary:**
* **Verification & Corrections:** Which AI-proposed scenarios were actually reachable in your microarchitecture, and how did you verify them in simulation?

---

## 3. Phase 3: Memory Hierarchy (Caches & TLB)

### 3.1 Design Summary
* **Cache (`rtl/cache.sv`):** Organization (direct-mapped vs. 2-way, block size, number of sets, replacement/write policy, backing memory latency).
* **TLB (`rtl/tlb.sv`) — Person 6 (`[TODO: Insert Full Name]`, `[TODO: Insert Student ID]`):**
  * **Organization & Parameters:** Fully associative, `ENTRIES = 4` (parameterized to support 4–8 entries; unit-tested with both 4 and 8 entries), **FIFO replacement** (invalid entries are filled in ascending index order first; once all entries are valid, `fifo_ptr_q` evicts the oldest entry and wraps modulo `ENTRIES`; hits do not update FIFO order).
  * **Entry Fields:** `valid`, `vpn` (`32 - PAGE_BITS` bits), `ppn` (`32 - PAGE_BITS` bits), and permission bits `perm[2:0] = {R, W, X}` (default/reset `3'b111` = read/write/execute allowed). Because the RV32I core has no page-fault exception trap path, `perm` is stored, populated from the page table during each walk, and exposed on `resp_perm` / `perm_ok` for inspection and unit testing without raising a new CPU trap.
  * **1 KB vs. 4 KB Page Choice:** The full-system default is `TLB_PAGE_BITS = 10` (**1 KB pages**), `TLB_ENTRIES = 4`, and `TLB_WALK_LATENCY = 4`, whereas the standalone unit test verifies both `PAGE_BITS = 10` and `PAGE_BITS = 12`. With 4 KB pages, the processor's 16 KB data memory (`dmem`) spans only 16 KB / 4 KB = **4 pages total**, so a 4-entry TLB would never suffer a capacity eviction or thrashing. Using 1 KB pages divides the 16 KB data memory into **16 pages**, letting 5-page and 6-page benchmarks exercise real FIFO evictions and thrashing while keeping all addresses below `0x4000`.
  * **Lookup & Hardware Single-Level Page Walker:** Hits in `S_IDLE` are purely combinational (`tlb_hit = 1`, `tlb_ready = 1`, `paddr = {ppn, vaddr[PAGE_BITS-1:0]}` in the **same cycle**, zero stall). On a miss, `tlb_ready` drops to `0`, blocking the cache (and `slow_mem` when `USE_CACHE = 0`) via `cache_req_valid = req_valid && tlb_ready` and stalling the pipeline via `mem_stall = req_valid && (!tlb_ready || !mem_ready)`. The internal FSM walks a small single-level page table array (`PT_ENTRIES = 32`, reset to identity `PPN = VPN` with identity fallback for VPNs outside the table, plus a `pt_we` write port used by `tb_tlb.sv` to test non-identity mappings such as `VPN 0x123 -> PPN 0x007`). Total miss stall is exactly `WALK_LATENCY` cycles (including the miss-detect cycle), followed by TLB refill and a zero-extra-stall replay hit on the next cycle.
  * **Exact Once-Per-Access Accounting & Bypass Modes:** Passing `downstream_ready` into `tlb.sv` together with `counted_q` and `replay_q` ensures every load and store is counted **exactly once** as either a TLB hit or a TLB miss (a hit followed by a multi-cycle cache miss stays one hit; the replay after a walk is never counted as a second hit). When `USE_TLB = 0`, `TLB_WALK_LATENCY = 0` gives zero translation cost (`ideal`), while `TLB_WALK_LATENCY > 0` stalls every access for `TLB_WALK_LATENCY` cycles and holds `tlb_ready = 1` until `mem_ready` completes so it cannot walk forever (`always_walk`).

### 3.2 Verification Testbenches, Test Cases & Hit-Rate Measurements
| Test File / Trace | Access Pattern (Spatial / Temporal / Conflict) | Cache Hit Rate (%) | TLB Hit Rate (%) | CPI Impact |
| :--- | :--- | :---: | :---: | :---: |
| | | | | |
| `tb/tb_tlb.sv` (`make tlb_unit`) | Unit test: reset, cold miss, walk latency (4 cyc), same-cycle hit, non-identity (`0x123 -> 0x007`), offset preservation, FIFO eviction, b2b hits/misses, `downstream_ready` backpressure, permissions, `PAGE_BITS=10/12`, `ENTRIES=8` | N/A (standalone) | p10: 10H/9M; p12: 1H/6M; e8: 8H/10M | PASS (0 errors) |
| `tb/programs/tlb_spatial.s` | Spatial locality (16 words, 1 page at `0x0800`) | 75.0% (cache on) | **97.0%** (32H / 1M, 4 stall cyc) | ideal: 2.14 → tlb: **2.16** (+4 cyc) vs. always_walk: 2.92 (+132 cyc) |
| `tb/programs/tlb_temporal.s` | Temporal locality (4 pages, 8 loop iters) | N/A (staggered sets) | **89.2%** (33H / 4M, 16 stall cyc) | ideal: 1.91 → tlb: **2.07** (+16 cyc) vs. always_walk: 3.40 (+148 cyc) |
| `tb/programs/tlb_thrash.s` | Capacity thrashing (5 pages > 4 FIFO entries, 6 iters) | N/A (staggered sets) | **0.0%** (0H / 36M, 144 stall cyc) | ideal: 2.15 → tlb: **3.66** (+144 cyc) vs. always_walk: 3.66 (+144 cyc) |
| `tb/programs/tlb_mixed.s` | Mixed (b2b hits/misses, store/load hits, 6-page evictions) | N/A (staggered sets) | **74.1%** (20H / 7M, 28 stall cyc) | ideal: 2.79 → tlb: **3.21** (+28 cyc) vs. always_walk: 4.38 (+108 cyc) |

**Full TLB Comparison (`make tlb_compare`, `USE_CACHE=1`, `MEM_LATENCY=8`, `TLB_ENTRIES=4`, `TLB_PAGE_BITS=10`, `TLB_WALK_LATENCY=4`):**

| Benchmark | Mode | Cycles | CPI | TLB Hits | TLB Misses | Hit Rate | TLB Stall Cycles | Total Mem Stall Cycles |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `tlb_spatial.s` | `ideal` (`USE_TLB=0, lat=0`) | 364 | 2.14 | 0 | 0 | 0.0% | 0 | 167 |
| `tlb_spatial.s` | `always_walk` (`USE_TLB=0, lat=4`) | 496 | 2.92 | 0 | 33 | 0.0% | 132 | 299 |
| `tlb_spatial.s` | `tlb` (`USE_TLB=1, lat=4`) | 368 | 2.16 | 32 | 1 | 97.0% | 4 | 171 |
| `tlb_temporal.s` | `ideal` (`USE_TLB=0, lat=0`) | 189 | 1.91 | 0 | 0 | 0.0% | 0 | 83 |
| `tlb_temporal.s` | `always_walk` (`USE_TLB=0, lat=4`) | 337 | 3.40 | 0 | 37 | 0.0% | 148 | 231 |
| `tlb_temporal.s` | `tlb` (`USE_TLB=1, lat=4`) | 205 | 2.07 | 33 | 4 | 89.2% | 16 | 99 |
| `tlb_thrash.s` | `ideal` (`USE_TLB=0, lat=0`) | 204 | 2.15 | 0 | 0 | 0.0% | 0 | 102 |
| `tlb_thrash.s` | `always_walk` (`USE_TLB=0, lat=4`) | 348 | 3.66 | 0 | 36 | 0.0% | 144 | 246 |
| `tlb_thrash.s` | `tlb` (`USE_TLB=1, lat=4`) | 348 | 3.66 | 0 | 36 | 0.0% | 144 | 246 |
| `tlb_mixed.s` | `ideal` (`USE_TLB=0, lat=0`) | 190 | 2.79 | 0 | 0 | 0.0% | 0 | 114 |
| `tlb_mixed.s` | `always_walk` (`USE_TLB=0, lat=4`) | 298 | 4.38 | 0 | 27 | 0.0% | 108 | 222 |
| `tlb_mixed.s` | `tlb` (`USE_TLB=1, lat=4`) | 218 | 3.21 | 20 | 7 | 74.1% | 28 | 142 |

* **Hand Verification (`tlb_spatial.s`):** 16 loop stores (`0x0800..0x083C`, all VPN 2) = 1 cold miss + 15 hits; 16 loop loads (VPN 2) = 16 hits; 1 final store (`0x0840`, VPN 2) = 1 hit. Total = 33 accesses → **32 hits, 1 miss (97.0%)**, `1 × 4 = 4` TLB stall cycles (`tlb`) vs. `33 × 4 = 132` (`always_walk`). Matches simulation exactly (`364 + 4 = 368`, `364 + 132 = 496`).
* Include waveform screenshots showing a cache miss stall (`resp_ready == 0`) followed by line fill and hit, and a TLB hit vs. miss.
  * `[TODO: Insert GTKWave Screenshot — TLB Hit (same-cycle tlb_hit=1, tlb_ready=1, zero stall)]`
  * `[TODO: Insert GTKWave Screenshot — TLB Miss, Walk FSM (S_WALK), Refill, and Replay Hit]`

### 3.3 Explicit AI Usage (Phase 3)
* **Tool(s) Used:** Antigravity (model: **Gemini Helium (High)**). *(Person 6 TLB portion only; other team members' Phase 3 cache AI usage should remain documented separately.)*
* **Prompts / Questions Asked:** Requested implementation of Person 6 (TLB + integration + traces + comparison + bonus assertions/coverage + report sections) following the repository's real RTL/testbench interfaces, `-Wall` cleanliness, and milestone verification gates.
* **AI Output Summary:** Generated `rtl/tlb.sv` (fully associative FIFO TLB, internal single-level page table defaulting to identity with write port, `WALK_LATENCY` walker FSM, permission bit storage), `tb/tb_tlb.sv` (`make tlb_unit`), TLB integration in `rtl/mem_stage.sv`, `rtl/core_top.sv`, and `tb/tb_core.sv` (`TLBSTATS`), 4 traces `tb/programs/tlb_{spatial,temporal,thrash,mixed}.s`, and `make tlb_compare`.
* **Verification & Corrections:**
  * `HANDOFF_TO_PERSON6_ALL_IN_ONE.md` was absent from the repository root, so all interfaces and conventions were verified directly against `rtl/tlb.sv`, `rtl/mem_stage.sv`, `rtl/core_top.sv`, `rtl/cache.sv`, `tb/tb_core.sv`, `Makefile`, `sw/asm.py`, `sw/golden_model.py`, and `sw/cov_report.py`.
  * Caught a real bug in the first draft of `tb/programs/tlb_spatial.s`: `lui x1, 0x00001` is not shifted left by 12 in `sw/asm.py` when prefixed with `0x`, producing `x1 = 0xFFFFF800` and failing `golden_model.py`; fixed to `li x1, 0x0800`, after which `tlb_spatial` passed and matched the hand calculation exactly.
  * Caught and removed a misaligned placeholder instruction (`lw x13, 0(x5)`) in `tb/programs/tlb_mixed.s` before simulation.
  * **What I verified in waveforms:** `[TODO: Fill in after inspecting tlb_dump.vcd / dump.vcd in GTKWave]`

---

## 4. Bonus: Assertions & Functional Coverage (Optional)

*(Complete this section if your group attempted the Bonus track.)*

### 4.1 Pipeline Invariants & Assertions
List the Verilator-compatible assertions (`assert(...)` / clocked checks) added (e.g., no instruction retires twice, no forwarding from squashed instructions, PC redirect within $N$ cycles on exception).

**Person 6 — TLB Assertions (`rtl/tlb.sv`, under `` `ifndef SYNTHESIS ``, clocked on `always_ff @(posedge clk or negedge rst_n)`):**
* **A12 (Unique Valid VPNs):** No two distinct valid TLB entries hold the same VPN (`!(valid_arr[i] && valid_arr[j] && vpn_arr[i] == vpn_arr[j])`).
* **A13 (Valid Hit):** Whenever `tlb_hit` is asserted, `valid_arr[hit_idx]` is `1` and `vpn_arr[hit_idx] == req_vpn`.
* **A14 (Page Offset Preserved):** Whenever `req_valid` is asserted, `paddr[PAGE_BITS-1:0] == vaddr[PAGE_BITS-1:0]`.
* **A15 (Bounded Walk Counter):** `walk_cnt_q <= WALK_DONE` always holds, ensuring the walker FSM cannot run past `WALK_LATENCY`.
* **Fault-Injection Proof:** Each of A12–A15 was verified to fire on a targeted temporary fault copy compiled with Verilator `--assert` and `tb/tb_tlb.sv`, then reverted (see saved log in conversation scratch: `tlb_fault_injection.log`).

### 4.2 Functional Coverage Results
Report the coverage points exercised (hazard types, exception causes, branch outcomes, cache/TLB hits and misses) using Verilator `--coverage` or custom cover counters.

**Person 6 — TLB Functional Coverage (`make tlb_cov`, `sw/cov_report.py cov_tlb/*.dat --module tlb --prefix cov_tlb_ --strict`):**
All 12 `cov_tlb_*` cover points (gated by registered enable `tlb_cov_en_q`, not `rst_n` directly) reached **12/12 (100.0%)** across `tb_tlb.sv` and `tlb_{spatial,temporal,thrash,mixed}.s`:

| Cover Point | Hits | Status |
| :--- | :---: | :---: |
| `cov_tlb_all_entries_used` | 803 | covered |
| `cov_tlb_back_to_back_hit` | 49 | covered |
| `cov_tlb_hit` | 104 | covered |
| `cov_tlb_load_hit` | 83 | covered |
| `cov_tlb_miss_after_miss` | 42 | covered |
| `cov_tlb_miss_cold` | 29 | covered |
| `cov_tlb_miss_evict` | 44 | covered |
| `cov_tlb_refill` | 73 | covered |
| `cov_tlb_replay_hit` | 73 | covered |
| `cov_tlb_store_hit` | 21 | covered |
| `cov_tlb_walk_done` | 73 | covered |
| `cov_tlb_walk_start` | 73 | covered |

### 4.3 Explicit AI Usage (Bonus)
* **Tool(s) Used / Prompts / Verification & Corrections:** Antigravity (**Gemini Helium (High)**) generated TLB assertions A12–A15, the 12 `cov_tlb_*` `cover property` points gated by `tlb_cov_en_q`, the `make tlb_cov` target (using dedicated `obj_dir_tlb_cov`, `obj_dir_tlb_cov_unit`, and `cov_tlb` directories), and a Python script running isolated fault-injection copies of `rtl/tlb.sv` to prove A12–A15 each trigger as intended. Verified 12/12 = 100.0% coverage via `sw/cov_report.py --strict` with zero warnings and exact counter consistency (`cold + evict = 29 + 44 = 73 = walk_start = walk_done = refill = replay_hit`; `load_hit + store_hit = 83 + 21 = 104 = hit`).
* **What I verified in waveforms:** `[TODO: Fill in after inspecting GTKWave]`
