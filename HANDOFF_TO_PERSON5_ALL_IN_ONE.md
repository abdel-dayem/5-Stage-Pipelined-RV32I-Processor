# Handoff to Person 5 (Post-Person 4 Merge)

- **Merged Commit on `main`:** `ded128f` (Person 4: Phase 2 — 2-bit BHT + BTB Branch Predictor, CPI Counters, Benchmarks & Bonus Coverage)
- **Previous Baseline:** `7ff227d` (Person 3: Branches + Precise Exceptions)

## Summary of Changes Merged by Person 4
1. **`rtl/branch_predictor.sv`**: 64-entry 2-bit saturating counter BHT + direct-mapped BTB, `ENABLE_DYNAMIC_BP` parameter, and non-synthesizable functional coverage counters under `` `ifndef SYNTHESIS ``.
2. **`rtl/if_stage.sv` & `rtl/core_top.sv`**: 5-level PC redirection priority (`MEM Trap > EX Mispredict / Misaligned Target > IF Dynamic Pred > stall_if > PC+4`), separate `IF/ID` and `ID/EX` prediction registers (`ctrl_t` untouched), `!trap_mem` update gating, and independent `ex_target_misaligned` handling.
3. **`tb/tb_bp.sv`**: Standalone unit test verifying cold miss, BHT saturation, BTB aliasing/overwrite, and functional coverage (`state_00=2, state_01=2, state_10=2, state_11=2, sat_up=1, sat_dn=1, btb_hit=6, btb_miss=2, btb_overwrite=1`).
4. **`tb/tb_core.sv`**: Stdout-only performance counters (`STATS: cycles, retired, CPI, branches, taken, mispreds, mispred_rate`). `retire_log.txt` format unchanged.
5. **New Benchmarks**: `tb/programs/bp_loop.s` (`132 cycles, CPI=1.06, 5.00% mispred`) and `tb/programs/bp_nested.s` (`134 cycles, CPI=1.17, 22.86% mispred`).
   - `sample_branch.s` improved from `31 cycles (CPI=1.55, 80.00% mispred)` to `27 cycles (CPI=1.35, 40.00% mispred)`.

## Verification Status
- All existing regression tests (including all 10 `exc_*` exception tests) PASS with 0 Verilator warnings and 0 assertion failures (`A1–A5`).
