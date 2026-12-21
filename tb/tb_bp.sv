// ============================================================
// tb_bp.sv — Unit testbench for branch_predictor (Person 4)
// Directed tests + functional-coverage report.
// Run:  make bp_unit
// ============================================================
`timescale 1ns/1ps

module tb_bp;
  logic        clk = 0;
  logic        rst_n = 0;

  logic [31:0] fetch_pc;
  logic        pred_taken_dyn, pred_taken_sta;
  logic [31:0] pred_target_dyn, pred_target_sta;

  logic        update_en;
  logic [31:0] update_pc;
  logic        update_taken;
  logic [31:0] update_target;

  branch_predictor #(.ENTRIES(64), .ENABLE_DYNAMIC_BP(1'b1)) dut_dyn (
      .clk(clk), .rst_n(rst_n),
      .fetch_pc(fetch_pc), .pred_taken(pred_taken_dyn), .pred_target(pred_target_dyn),
      .update_en(update_en), .update_pc(update_pc), .update_taken(update_taken), .update_target(update_target)
  );

  branch_predictor #(.ENTRIES(64), .ENABLE_DYNAMIC_BP(1'b0)) dut_sta (
      .clk(clk), .rst_n(rst_n),
      .fetch_pc(fetch_pc), .pred_taken(pred_taken_sta), .pred_target(pred_target_sta),
      .update_en(update_en), .update_pc(update_pc), .update_taken(update_taken), .update_target(update_target)
  );

  always #5 clk <= ~clk;

  int errors = 0;
  int c00, c01, c10, c11, csu, csd, chit, cmiss, cow;

  task automatic do_update(input logic [31:0] pc, input logic taken, input logic [31:0] target);
    @(negedge clk);
    update_en = 1'b1; update_pc = pc; update_taken = taken; update_target = target;
    @(posedge clk);
    #1;
    update_en = 1'b0;
  endtask

  // Check dynamic prediction for a PC (static must ALWAYS be not-taken, PC+4)
  task automatic check(input string name, input logic [31:0] pc,
                       input logic exp_taken, input logic [31:0] exp_target);
    fetch_pc = pc; #1;
    if (pred_taken_dyn !== exp_taken || (exp_taken && pred_target_dyn !== exp_target)) begin
      $error("[%s] pc=%08h dyn: taken=%b target=%08h (expected taken=%b target=%08h)",
             name, pc, pred_taken_dyn, pred_target_dyn, exp_taken, exp_target);
      errors++;
    end
    if (!exp_taken && pred_target_dyn !== pc + 32'd4) begin
      $error("[%s] pc=%08h not-taken target must be PC+4, got %08h", name, pc, pred_target_dyn);
      errors++;
    end
    if (pred_taken_sta !== 1'b0 || pred_target_sta !== pc + 32'd4) begin
      $error("[%s] pc=%08h static predictor must be Not-Taken/PC+4", name, pc);
      errors++;
    end
  endtask

  initial begin
    $dumpfile("bp_dump.vcd");
    $dumpvars(0, tb_bp);

    fetch_pc = 0; update_en = 0; update_pc = 0; update_taken = 0; update_target = 0;
    rst_n = 0; repeat (2) @(posedge clk); rst_n = 1; #1;

    // T1: cold miss
    check("T1 cold miss", 32'h10, 1'b0, 32'h14);

    // T2: saturating counter up: 01 -> 10 -> 11 -> 11 ; BTB trained on first taken
    do_update(32'h10, 1'b1, 32'h40);                 // 01 -> 10
    check("T2 taken after 1st taken (weakly taken)", 32'h10, 1'b1, 32'h40);
    do_update(32'h10, 1'b1, 32'h40);                 // 10 -> 11
    do_update(32'h10, 1'b1, 32'h40);                 // 11 -> 11 (sat up)

    // T3: hysteresis + saturating down: 11 -> 10 (still taken) -> 01 -> 00 -> 00
    do_update(32'h10, 1'b0, 32'h40);                 // 11 -> 10
    check("T3 hysteresis: one NT does not flip", 32'h10, 1'b1, 32'h40);
    do_update(32'h10, 1'b0, 32'h40);                 // 10 -> 01
    check("T3 predict NT at 01", 32'h10, 1'b0, 32'h14);
    do_update(32'h10, 1'b0, 32'h40);                 // 01 -> 00
    do_update(32'h10, 1'b0, 32'h40);                 // 00 -> 00 (sat down)
    do_update(32'h10, 1'b1, 32'h40);                 // 00 -> 01 : one taken from SNT is still NT
    check("T3 recover from 00 needs 2 takens", 32'h10, 1'b0, 32'h14);

    // T4: BTB aliasing (0x110 has same index as 0x10, different tag)
    do_update(32'h110, 1'b1, 32'h200);               // overwrites BTB entry of 0x10
    check("T4 old PC misses after overwrite (tag mismatch)", 32'h10, 1'b0, 32'h14);
    // BHT counter is shared (tag-less): 01 -> 10 after taken, so 0x110 predicts taken now
    check("T4 new PC hits after overwrite", 32'h110, 1'b1, 32'h200);

    // T5: independent indices do not interfere
    do_update(32'h20, 1'b1, 32'h80);
    do_update(32'h20, 1'b1, 32'h80);
    check("T5 pc=0x20", 32'h20, 1'b1, 32'h80);
    check("T5 pc=0x110 unaffected", 32'h110, 1'b1, 32'h200);

    // T6: target change for same PC updates the BTB target
    do_update(32'h20, 1'b1, 32'h90);
    check("T6 retarget", 32'h20, 1'b1, 32'h90);

    // T7: misaligned target must NOT be written to the BTB
    do_update(32'h30, 1'b1, 32'h0000_0042);          // BHT 01->10 but BTB not written
    do_update(32'h30, 1'b1, 32'h0000_0042);
    check("T7 misaligned target never predicted", 32'h30, 1'b0, 32'h34);

    // T8: not-taken update on an unseen PC must not allocate a BTB entry
    do_update(32'h50, 1'b0, 32'h60);
    check("T8 NT update allocates nothing", 32'h50, 1'b0, 32'h54);

    // T9: update_en=0 must not change state
    @(negedge clk); update_en = 1'b0; update_pc = 32'h20; update_taken = 1'b0; update_target = 32'h0;
    repeat (3) @(posedge clk); #1;
    check("T9 no update when update_en=0", 32'h20, 1'b1, 32'h90);

    // T11: high PCs exercise the upper tag bits (same index 0x04, different tags)
    do_update(32'h8000_0010, 1'b1, 32'h8000_0100);
    do_update(32'h4000_0010, 1'b1, 32'h4000_0200);
    check("T11 high PC tag A miss after overwrite", 32'h8000_0010, 1'b0, 32'h8000_0014);
    check("T11 high PC tag B hit", 32'h4000_0010, 1'b1, 32'h4000_0200);
    do_update(32'hF000_0FFC, 1'b1, 32'hF000_0000);
    do_update(32'hF000_0FFC, 1'b1, 32'hF000_0000);
    check("T11 top-of-range PC", 32'hF000_0FFC, 1'b1, 32'hF000_0000);

    // Snapshot coverage BEFORE the reset test (reset clears the counters)
    c00=dut_dyn.cov_state_00; c01=dut_dyn.cov_state_01; c10=dut_dyn.cov_state_10; c11=dut_dyn.cov_state_11;
    csu=dut_dyn.cov_sat_up; csd=dut_dyn.cov_sat_dn; chit=dut_dyn.cov_btb_hit; cmiss=dut_dyn.cov_btb_miss; cow=dut_dyn.cov_btb_overwrite;
    $display("COVERAGE: state_00=%0d state_01=%0d state_10=%0d state_11=%0d",
             c00, c01, c10, c11);
    $display("COVERAGE: sat_up=%0d sat_dn=%0d btb_hit=%0d btb_miss=%0d btb_overwrite=%0d",
             csu, csd, chit, cmiss, cow);

    // Coverage closure: every bin must be hit at least once
    if (c00==0 || c01==0 || c10==0 || c11==0 ||
        csu==0 || csd==0 || chit==0 ||
        cmiss==0 || cow==0) begin
      $error("Coverage hole: at least one bin was never hit");
      errors++;
    end

    // T10: asynchronous reset clears predictor
    rst_n = 0; #1; rst_n = 1; #1;
    check("T10 after reset pc=0x20", 32'h20, 1'b0, 32'h24);
    check("T10 after reset pc=0x110", 32'h110, 1'b0, 32'h114);

    if (errors == 0) $display("PASS: All branch_predictor unit tests passed (0 errors)");
    else             $display("FAIL: %0d error(s)", errors);
    $finish;
  end
endmodule
