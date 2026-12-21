// ============================================================
// tb_core.sv — Verilator 5+ self-checking testbench harness.
// Phase 2 (Person 4): Added CPI & Branch Prediction stats ($display only).
// ============================================================
`timescale 1ns/1ps

module tb_core #(
    // Override with: verilator ... -GENABLE_DYNAMIC_BP=0  (static Always-Not-Taken baseline)
    parameter bit ENABLE_DYNAMIC_BP = 1'b1
);

  logic clk   = 1'b0;
  logic rst_n = 1'b0;

  core_top #(.ENABLE_DYNAMIC_BP(ENABLE_DYNAMIC_BP)) dut (
      .clk  (clk),
      .rst_n(rst_n)
  );

  always #5 clk <= ~clk;

  integer trace_fd;
  string  program_hex;
  int     max_cycles;
  int     cycle_count = 0;
  string  mode_s = ENABLE_DYNAMIC_BP ? "dynamic" : "static";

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
