// ============================================================
// tb_core.sv — Verilator 5+ self-checking testbench harness.
// Phase 2 (Person 4): Added CPI & Branch Prediction stats ($display only).
// ============================================================
`timescale 1ns/1ps

module tb_core #(
    // Override with: verilator ... -GENABLE_DYNAMIC_BP=0  (static Always-Not-Taken baseline)
    parameter bit ENABLE_DYNAMIC_BP = 1'b1,
    // Phase 3 memory configuration (override with -GUSE_CACHE=0 -GMEM_LATENCY=1 ...)
    //   cache    : -GUSE_CACHE=1 -GMEM_LATENCY=8   (default)
    //   no cache : -GUSE_CACHE=0 -GMEM_LATENCY=8
    //   ideal    : -GUSE_CACHE=0 -GMEM_LATENCY=1
    parameter int USE_CACHE        = 1,
    parameter int MEM_LATENCY      = 8,
    parameter int MEM_BURST        = 1,
    // Phase 3 TLB configuration (override with -GUSE_TLB=0 -GTLB_WALK_LATENCY=0 ...)
    //   tlb         : -GUSE_TLB=1 -GTLB_WALK_LATENCY=4   (default)
    //   always_walk : -GUSE_TLB=0 -GTLB_WALK_LATENCY=4
    //   ideal       : -GUSE_TLB=0 -GTLB_WALK_LATENCY=0
    parameter int USE_TLB          = 1,
    parameter int TLB_ENTRIES      = 4,
    parameter int TLB_PAGE_BITS    = 10,
    parameter int TLB_WALK_LATENCY = 4
);

  logic clk   = 1'b0;
  logic rst_n = 1'b0;

  core_top #(
      .ENABLE_DYNAMIC_BP(ENABLE_DYNAMIC_BP),
      .USE_CACHE        (USE_CACHE),
      .MEM_LATENCY      (MEM_LATENCY),
      .MEM_BURST        (MEM_BURST),
      .USE_TLB          (USE_TLB),
      .TLB_ENTRIES      (TLB_ENTRIES),
      .TLB_PAGE_BITS    (TLB_PAGE_BITS),
      .TLB_WALK_LATENCY (TLB_WALK_LATENCY)
  ) dut (
      .clk  (clk),
      .rst_n(rst_n)
  );

  always #5 clk <= ~clk;

  integer trace_fd;
  string  program_hex;
  int     max_cycles;
  int     cycle_count = 0;
  string  mode_s = ENABLE_DYNAMIC_BP ? "dynamic" : "static";
  string  mem_s  = (USE_CACHE != 0) ? "cache" : (MEM_LATENCY == 1 ? "ideal" : "nocache");
  string  tlb_s  = (USE_TLB != 0) ? "tlb" : (TLB_WALK_LATENCY == 0 ? "ideal" : "always_walk");
  int     mem_stall_cycles = 0;
  int     tlb_stall_cycles = 0;

  // Performance counters (stdout only — never written to retire_log.txt)
  int retired_instrs   = 0;
  int total_branches   = 0;
  int taken_branches   = 0;
  int mispredict_count = 0;

  initial begin
    if (!$value$plusargs("PROGRAM=%s", program_hex))
      program_hex = "tb/programs/sample_hazards.hex";
    if (!$value$plusargs("MAX_CYCLES=%d", max_cycles))
      max_cycles = 1000;

    $dumpfile("dump.vcd");
    $dumpvars(0, tb_core);

    $readmemh(program_hex, dut.if_stage_inst.imem_inst.mem);

    trace_fd = $fopen("retire_log.txt", "w");
    if (trace_fd == 0) begin
      $fatal(1, "ERROR: could not open retire_log.txt for writing");
    end

    rst_n = 1'b0;
    repeat (2) @(posedge clk);
    rst_n = 1'b1;

    while (cycle_count < max_cycles) begin
      @(posedge clk);
      cycle_count++;
    end

    $fclose(trace_fd);
    $display("tb_core: reached MAX_CYCLES (%0d) on %s", max_cycles, program_hex);
    $finish;
  end

  logic [31:0] retire_pc;
  assign retire_pc = dut.memwb_pc4_q - 32'd4;

  // Track branch stats in EX stage (exclude squashed by MEM trap)
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      total_branches   <= 0;
      taken_branches   <= 0;
      mispredict_count <= 0;
    end else if (dut.bp_update_en) begin
      total_branches <= total_branches + 1;
      if (dut.jump_taken_ex) taken_branches <= taken_branches + 1;
      if (dut.mispredict_ex) mispredict_count <= mispredict_count + 1;
    end
  end

  // Cycles the pipeline spent frozen waiting for memory / TLB
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mem_stall_cycles <= 0;
      tlb_stall_cycles <= 0;
    end else begin
      if (dut.mem_stall)     mem_stall_cycles <= mem_stall_cycles + 1;
      if (dut.mem_tlb_stall) tlb_stall_cycles <= tlb_stall_cycles + 1;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      retired_instrs <= 0;
    end else if (dut.memwb_valid_q) begin
      retired_instrs <= retired_instrs + 1;
      if (dut.memwb_ctrl_q.is_ebreak) begin
        int final_retired;
        real cpi, mispred_rate;
        final_retired = retired_instrs + 1;
        cpi = (final_retired > 0) ? (real'(cycle_count) / real'(final_retired)) : 0.0;
        mispred_rate = (total_branches > 0) ? (100.0 * real'(mispredict_count) / real'(total_branches)) : 0.0;
        $fclose(trace_fd);
        $display("tb_core: EBREAK retired at PC=0x%08h after %0d cycles (%s)",
                 retire_pc, cycle_count, program_hex);
        $display("STATS: mode=%0s cycles=%0d retired=%0d CPI=%0.2f branches=%0d taken=%0d mispreds=%0d mispred_rate=%0.2f%%",
                 mode_s, cycle_count, final_retired, cpi, total_branches, taken_branches, mispredict_count, mispred_rate);
        $display("MEMSTATS: mem=%0s latency=%0d cycles=%0d CPI=%0.2f mem_stall_cycles=%0d load_hit=%0d load_miss=%0d load_hit_rate=%0.1f%% store_hit=%0d store_miss=%0d",
                 mem_s, MEM_LATENCY, cycle_count, cpi, mem_stall_cycles,
                 dut.mem_ld_hit_cnt, dut.mem_ld_miss_cnt,
                 (dut.mem_ld_hit_cnt + dut.mem_ld_miss_cnt > 0) ? 100.0 * real'(dut.mem_ld_hit_cnt) / real'(dut.mem_ld_hit_cnt + dut.mem_ld_miss_cnt) : 0.0,
                 dut.mem_st_hit_cnt, dut.mem_st_miss_cnt);
        $display("TLBSTATS: tlb=%0s walk_lat=%0d cycles=%0d CPI=%0.2f hits=%0d misses=%0d hit_rate=%0.1f%% tlb_stall_cycles=%0d mem_stall_cycles=%0d",
                 tlb_s, TLB_WALK_LATENCY, cycle_count, cpi,
                 dut.mem_tlb_hit_cnt, dut.mem_tlb_miss_cnt,
                 (dut.mem_tlb_hit_cnt + dut.mem_tlb_miss_cnt > 0) ? 100.0 * real'(dut.mem_tlb_hit_cnt) / real'(dut.mem_tlb_hit_cnt + dut.mem_tlb_miss_cnt) : 0.0,
                 tlb_stall_cycles, mem_stall_cycles);
        $finish;
      end else if (dut.memwb_ctrl_q.reg_write && (dut.memwb_rd_addr_q != 5'd0)) begin
        $fdisplay(trace_fd, "%08h R %0d %08h",
                  retire_pc, dut.memwb_rd_addr_q, dut.memwb_wb_data_q);
      end else if (dut.memwb_ctrl_q.mem_write) begin
        $fdisplay(trace_fd, "%08h M %08h %08h %0d",
                  retire_pc, dut.memwb_store_addr_q, dut.memwb_store_data_q,
                  dut.memwb_ctrl_q.mem_size);
      end
    end
  end

endmodule : tb_core
