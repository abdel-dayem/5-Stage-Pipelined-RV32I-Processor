# ============================================================
# Makefile — RV32I Pipelined Core (Verilator 5+)
# ============================================================
VERILATOR  = verilator
PYTHON     ?= python3
TOP_MODULE ?= tb_core
BUILD_DIR  = obj_dir
SIM_BIN    = $(BUILD_DIR)/V$(TOP_MODULE)

PROGRAM    ?= tb/programs/sample_hazards.s
MAX_CYCLES ?= 1000
# Optional: make test PROGRAM=... TRAP_VECTOR=0x100  (RTL handler address is fixed at 0x100)
TRAP_VECTOR ?=
TRAP_ARG     = $(if $(TRAP_VECTOR),--trap-vector $(TRAP_VECTOR),)

# List rv32i_pkg.sv first so all modules see shared types
RTL_SRCS = rtl/rv32i_pkg.sv \
           rtl/regfile.sv \
           rtl/alu.sv \
           rtl/imem.sv \
           rtl/dmem.sv \
           rtl/if_stage.sv \
           rtl/id_stage.sv \
           rtl/ex_stage.sv \
           rtl/mem_stage.sv \
           rtl/wb_stage.sv \
           rtl/hazard_unit.sv \
           rtl/branch_predictor.sv \
           rtl/slow_mem.sv \
           rtl/cache.sv \
           rtl/tlb.sv \
           rtl/core_top.sv

TB_SRCS  = tb/tb_core.sv

# Verilator 5 flags
VFLAGS = --binary --timing --trace --assert -Wall \
         --timescale 1ns/1ps \
         -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
         --top-module $(TOP_MODULE) \
         --Mdir $(BUILD_DIR)

.PHONY: all build test assemble clean bp_compare bp_unit cache_unit mem_compare cache_cov hazard_cov tlb_unit tlb_compare tlb_cov exc_cov

all: test

build: $(SIM_BIN)

$(SIM_BIN): $(RTL_SRCS) $(TB_SRCS)
	$(VERILATOR) $(VFLAGS) $(RTL_SRCS) $(TB_SRCS)

test: build
	$(PYTHON) sw/run_test.py $(PROGRAM) --sim $(SIM_BIN) --max-cycles $(MAX_CYCLES) $(TRAP_ARG)

assemble:
	$(PYTHON) sw/asm.py $(PROGRAM)

# ---- Phase 2 / Person 4: static vs dynamic predictor comparison ----
BP_PROGS ?= sample_branch bp_loop bp_nested bp_alias
STATIC_DIR = obj_dir_static
bp_compare: build
	$(VERILATOR) $(VFLAGS) -GENABLE_DYNAMIC_BP=0 --Mdir $(STATIC_DIR) $(RTL_SRCS) $(TB_SRCS)
	@for p in $(BP_PROGS); do \
	  for m in "static:$(STATIC_DIR)" "dynamic:$(BUILD_DIR)"; do \
	    echo "--- $$p [$${m%%:*}]"; \
	    $(PYTHON) sw/run_test.py tb/programs/$$p.s --sim $${m#*:}/V$(TOP_MODULE) --max-cycles 5000 | grep -E "STATS|PASS|FAIL"; \
	  done; \
	done

# ---- Predictor unit test + functional coverage counters (printed + closure-checked in tb_bp) ----
BP_UNIT_DIR = obj_dir_bp
bp_unit:
	$(VERILATOR) --cc --exe --build --timing --trace --assert --coverage -Wall --timescale 1ns/1ps \
	  -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	  --top-module tb_bp --Mdir $(BP_UNIT_DIR) \
	  rtl/rv32i_pkg.sv rtl/branch_predictor.sv tb/tb_bp.sv tb/bp_main.cpp
	./$(BP_UNIT_DIR)/Vtb_bp
	verilator_coverage --annotate cov_annot --annotate-min 1 coverage.dat
	@echo "Coverage annotated sources: cov_annot/  (lines marked '%' were never executed)"

# ---- Phase 3 / Person 5: ideal memory vs slow memory (no cache) vs slow memory + cache ----
MEM_PROGS ?= cache_spatial cache_temporal cache_conflict cache_subword cache_branch
IDEAL_DIR   = obj_dir_ideal
NOCACHE_DIR = obj_dir_nocache
mem_compare: build
	$(VERILATOR) $(VFLAGS) -GUSE_CACHE=0 -GMEM_LATENCY=1 --Mdir $(IDEAL_DIR)   $(RTL_SRCS) $(TB_SRCS)
	$(VERILATOR) $(VFLAGS) -GUSE_CACHE=0 -GMEM_LATENCY=8 --Mdir $(NOCACHE_DIR) $(RTL_SRCS) $(TB_SRCS)
	@for p in $(MEM_PROGS); do \
	  $(PYTHON) sw/asm.py tb/programs/$$p.s -o tb/programs/$$p.hex > /dev/null; \
	  for m in "ideal:$(IDEAL_DIR)" "nocache:$(NOCACHE_DIR)" "cache:$(BUILD_DIR)"; do \
	    echo "--- $$p [$${m%%:*}]"; \
	    $(PYTHON) sw/run_test.py tb/programs/$$p.s --sim $${m#*:}/V$(TOP_MODULE) --max-cycles 20000 | grep -E "PASS|FAIL"; \
	    ./$${m#*:}/V$(TOP_MODULE) +PROGRAM=tb/programs/$$p.hex +MAX_CYCLES=20000 | grep MEMSTATS; \
	  done; \
	done

# ---- Phase 3 BONUS / Person 5: cache assertions are always on (--assert);
#      functional coverage = `cover property` points inside cache.sv ----
# Runs the unit test + all cache programs with coverage enabled and prints one table.
CACHE_PROGS  ?= cache_spatial cache_temporal cache_conflict cache_subword cache_branch
COV_DIR      = obj_dir_cov
COV_UNIT_DIR = obj_dir_cov_unit
COV_FLAGS    = --cc --exe --build --timing --assert --coverage -Wall --timescale 1ns/1ps \
               -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-UNOPTFLAT
cache_cov:
	rm -rf cov $(COV_DIR) $(COV_UNIT_DIR)
	mkdir -p cov
	$(VERILATOR) $(COV_FLAGS) --top-module tb_cache -CFLAGS "-DTOPNAME=Vtb_cache" --Mdir $(COV_UNIT_DIR) \
	  rtl/dmem.sv rtl/slow_mem.sv rtl/cache.sv tb/tb_cache.sv tb/cov_main.cpp
	./$(COV_UNIT_DIR)/Vtb_cache +COVFILE=cov/unit_test.dat | grep -E "tb_cache: (PASS|FAIL)"
	$(VERILATOR) $(COV_FLAGS) --top-module $(TOP_MODULE) -CFLAGS "-DTOPNAME=V$(TOP_MODULE)" --Mdir $(COV_DIR) \
	  $(RTL_SRCS) $(TB_SRCS) tb/cov_main.cpp
	@for p in $(CACHE_PROGS); do \
	  $(PYTHON) sw/asm.py tb/programs/$$p.s -o tb/programs/$$p.hex > /dev/null; \
	  ./$(COV_DIR)/V$(TOP_MODULE) +PROGRAM=tb/programs/$$p.hex +MAX_CYCLES=20000 +COVFILE=cov/$$p.dat | grep -E "EBREAK|%Error"; \
	done
	$(PYTHON) sw/cov_report.py cov/*.dat

# ---- Phase 1 BONUS / Person 2: hazard functional coverage (`cover property` in core_top.sv) ----
HAZARD_PROGS ?= phase0_basic sample_hazards test_load_use lu_rs2_only lu_store_dep lu_pointer_chase lu_distance2 fwd_exmem fwd_memwb fwd_priority fwd_x0_protect fwd_store_jalr
hazard_cov:
	rm -rf cov_haz $(COV_DIR)
	mkdir -p cov_haz
	$(VERILATOR) $(COV_FLAGS) --top-module $(TOP_MODULE) -CFLAGS "-DTOPNAME=V$(TOP_MODULE)" --Mdir $(COV_DIR) \
	  $(RTL_SRCS) $(TB_SRCS) tb/cov_main.cpp
	@for p in $(HAZARD_PROGS); do \
	  $(PYTHON) sw/asm.py tb/programs/$$p.s -o tb/programs/$$p.hex > /dev/null; \
	  ./$(COV_DIR)/V$(TOP_MODULE) +PROGRAM=tb/programs/$$p.hex +MAX_CYCLES=5000 +COVFILE=cov_haz/$$p.dat | grep -E "EBREAK|%Error"; \
	done
	$(PYTHON) sw/cov_report.py cov_haz/*.dat --module core_top --prefix cov_haz_ --strict

# ---- Phase 2 BONUS / Person 3: exception + branch functional coverage (`cover property` in core_top.sv) ----
EXC_COV_DIR = obj_dir_exc_cov
EXC_PROGS ?= sample_branch br_taken br_not_taken br_sign_unsign br_load_use br_chain br_shadow exc_ecall exc_illegal exc_misalign_ld exc_misalign_st exc_no_false_trap exc_trap_loaduse exc_ld_dep exc_vs_branch exc_shadow exc_misalign_target
exc_cov:
	rm -rf cov_exc $(EXC_COV_DIR)
	mkdir -p cov_exc
	$(VERILATOR) $(COV_FLAGS) --top-module $(TOP_MODULE) -CFLAGS "-DTOPNAME=V$(TOP_MODULE)" --Mdir $(EXC_COV_DIR) \
	  $(RTL_SRCS) $(TB_SRCS) tb/cov_main.cpp
	@for p in $(EXC_PROGS); do \
	  $(PYTHON) sw/asm.py tb/programs/$$p.s -o tb/programs/$$p.hex > /dev/null; \
	  ./$(EXC_COV_DIR)/V$(TOP_MODULE) +PROGRAM=tb/programs/$$p.hex +MAX_CYCLES=20000 +COVFILE=cov_exc/$$p.dat | grep -E "EBREAK|%Error"; \
	done
	$(PYTHON) sw/cov_report.py cov_exc/*.dat --module core_top --prefix cov_exc_ --strict

# ---- Phase 3 / Person 5: stand-alone cache unit test (tb/tb_cache.sv) ----
CACHE_UNIT_DIR = obj_dir_cache
cache_unit:
	$(VERILATOR) --binary --timing --trace --assert -Wall --timescale 1ns/1ps \
	  -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	  --top-module tb_cache --Mdir $(CACHE_UNIT_DIR) \
	  rtl/dmem.sv rtl/slow_mem.sv rtl/cache.sv tb/tb_cache.sv
	./$(CACHE_UNIT_DIR)/Vtb_cache

# ---- Phase 3 / Person 6: stand-alone TLB unit test (tb/tb_tlb.sv) ----
TLB_UNIT_DIR = obj_dir_tlb
tlb_unit:
	$(VERILATOR) --binary --timing --trace --assert -Wall --timescale 1ns/1ps \
	  -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	  --top-module tb_tlb --Mdir $(TLB_UNIT_DIR) \
	  rtl/tlb.sv tb/tb_tlb.sv
	./$(TLB_UNIT_DIR)/Vtb_tlb

# ---- Phase 3 / Person 6: ideal vs always-walk vs TLB comparison ----
TLB_PROGS          ?= tlb_spatial tlb_temporal tlb_thrash tlb_mixed
TLB_IDEAL_DIR       = obj_dir_tlb_ideal
TLB_ALWAYS_WALK_DIR = obj_dir_tlb_walk
tlb_compare: build
	$(VERILATOR) $(VFLAGS) -GUSE_TLB=0 -GTLB_WALK_LATENCY=0 --Mdir $(TLB_IDEAL_DIR)       $(RTL_SRCS) $(TB_SRCS)
	$(VERILATOR) $(VFLAGS) -GUSE_TLB=0 -GTLB_WALK_LATENCY=4 --Mdir $(TLB_ALWAYS_WALK_DIR) $(RTL_SRCS) $(TB_SRCS)
	@for p in $(TLB_PROGS); do \
	  $(PYTHON) sw/asm.py tb/programs/$$p.s -o tb/programs/$$p.hex > /dev/null; \
	  for m in "ideal:$(TLB_IDEAL_DIR)" "always_walk:$(TLB_ALWAYS_WALK_DIR)" "tlb:$(BUILD_DIR)"; do \
	    echo "--- $$p [$${m%%:*}]"; \
	    $(PYTHON) sw/run_test.py tb/programs/$$p.s --sim $${m#*:}/V$(TOP_MODULE) --max-cycles 20000 | grep -E "PASS|FAIL"; \
	    ./$${m#*:}/V$(TOP_MODULE) +PROGRAM=tb/programs/$$p.hex +MAX_CYCLES=20000 | grep TLBSTATS; \
	  done; \
	done

# ---- Phase 3 BONUS / Person 6: TLB assertions + functional coverage (`cover property` in tlb.sv) ----
TLB_COV_DIR      = obj_dir_tlb_cov
TLB_COV_UNIT_DIR = obj_dir_tlb_cov_unit
tlb_cov:
	rm -rf cov_tlb $(TLB_COV_DIR) $(TLB_COV_UNIT_DIR)
	mkdir -p cov_tlb
	$(VERILATOR) $(COV_FLAGS) --top-module tb_tlb -CFLAGS "-DTOPNAME=Vtb_tlb" --Mdir $(TLB_COV_UNIT_DIR) \
	  rtl/tlb.sv tb/tb_tlb.sv tb/cov_main.cpp
	./$(TLB_COV_UNIT_DIR)/Vtb_tlb +COVFILE=cov_tlb/unit_test.dat | grep -E "tb_tlb: (PASS|FAIL)|%Error"
	$(VERILATOR) $(COV_FLAGS) --top-module $(TOP_MODULE) -CFLAGS "-DTOPNAME=V$(TOP_MODULE)" --Mdir $(TLB_COV_DIR) \
	  $(RTL_SRCS) $(TB_SRCS) tb/cov_main.cpp
	@for p in $(TLB_PROGS); do \
	  $(PYTHON) sw/asm.py tb/programs/$$p.s -o tb/programs/$$p.hex > /dev/null; \
	  ./$(TLB_COV_DIR)/V$(TOP_MODULE) +PROGRAM=tb/programs/$$p.hex +MAX_CYCLES=20000 +COVFILE=cov_tlb/$$p.dat | grep -E "EBREAK|%Error"; \
	done
	$(PYTHON) sw/cov_report.py cov_tlb/*.dat --module tlb --prefix cov_tlb_ --strict

clean:
	rm -rf $(CACHE_UNIT_DIR) $(TLB_UNIT_DIR) $(IDEAL_DIR) $(NOCACHE_DIR) $(TLB_IDEAL_DIR) $(TLB_ALWAYS_WALK_DIR) $(COV_DIR) $(COV_UNIT_DIR) $(TLB_COV_DIR) $(TLB_COV_UNIT_DIR) cov cov_haz cov_tlb cov_exc $(EXC_COV_DIR) $(BUILD_DIR) $(STATIC_DIR) $(BP_UNIT_DIR) cov_annot *.dat *.vcd retire_log.txt golden_log.txt
