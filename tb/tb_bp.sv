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

  // Dynamic Predictor (ENABLE_DYNAMIC_BP = 1)
  branch_predictor #(.ENTRIES(64), .ENABLE_DYNAMIC_BP(1'b1)) dut_dyn (
      .clk(clk), .rst_n(rst_n),
      .fetch_pc(fetch_pc), .pred_taken(pred_taken_dyn), .pred_target(pred_target_dyn),
      .update_en(update_en), .update_pc(update_pc), .update_taken(update_taken), .update_target(update_target)
  );

  // Static Predictor (ENABLE_DYNAMIC_BP = 0)
  branch_predictor #(.ENTRIES(64), .ENABLE_DYNAMIC_BP(1'b0)) dut_sta (
      .clk(clk), .rst_n(rst_n),
      .fetch_pc(fetch_pc), .pred_taken(pred_taken_sta), .pred_target(pred_target_sta),
      .update_en(update_en), .update_pc(update_pc), .update_taken(update_taken), .update_target(update_target)
  );

  always #5 clk <= ~clk;

  task automatic do_update(input logic [31:0] pc, input logic taken, input logic [31:0] target);
    @(negedge clk);
    update_en     = 1'b1;
    update_pc     = pc;
    update_taken  = taken;
    update_target = target;
    @(posedge clk);
    #1;
    update_en = 1'b0;
  endtask

  initial begin
    $dumpfile("bp_dump.vcd");
    $dumpvars(0, tb_bp);

    fetch_pc = 32'h0000_0000;
    update_en = 0; update_pc = 0; update_taken = 0; update_target = 0;

    // Reset
    rst_n = 0;
    repeat (2) @(posedge clk);
    rst_n = 1;
    #1;

    // 1. Cold miss test (PC=0x10)
    fetch_pc = 32'h0000_0010; #1;
    assert(pred_taken_dyn == 1'b0 && pred_target_dyn == 32'h0000_0014) else $fatal(1, "Cold miss failed");
    assert(pred_taken_sta == 1'b0) else $fatal(1, "Static failed");

    // 2. Train PC=0x10 Taken twice: 01 -> 10 -> 11 (and saturate at 11)
    do_update(32'h0000_0010, 1'b1, 32'h0000_0040); // 01 -> 10
    fetch_pc = 32'h0000_0010; #1;
    assert(pred_taken_dyn == 1'b1 && pred_target_dyn == 32'h0000_0040) else $fatal(1, "Predict taken after 1st taken failed");
    assert(pred_taken_sta == 1'b0) else $fatal(1, "Static must stay 0");

    do_update(32'h0000_0010, 1'b1, 32'h0000_0040); // 10 -> 11
    do_update(32'h0000_0010, 1'b1, 32'h0000_0040); // 11 -> 11 (saturate up)

    // 3. Train Not-Taken down to 00 and saturate at 00
    do_update(32'h0000_0010, 1'b0, 32'h0000_0040); // 11 -> 10
    do_update(32'h0000_0010, 1'b0, 32'h0000_0040); // 10 -> 01
    fetch_pc = 32'h0000_0010; #1;
    assert(pred_taken_dyn == 1'b0) else $fatal(1, "Should predict NT at 01");
    do_update(32'h0000_0010, 1'b0, 32'h0000_0040); // 01 -> 00
    do_update(32'h0000_0010, 1'b0, 32'h0000_0040); // 00 -> 00 (saturate down)

    // 4. BTB Aliasing / Overwrite test (same index as 0x10 -> 0x110 since ENTRIES=64 => stride 0x100)
    do_update(32'h0000_0110, 1'b1, 32'h0000_0200);
    fetch_pc = 32'h0000_0010; #1;
    assert(pred_taken_dyn == 1'b0) else $fatal(1, "Tag mismatch should miss BTB");

    $display("PASS: All branch_predictor unit tests passed!");
    $display("COVERAGE: state_00=%0d state_01=%0d state_10=%0d state_11=%0d",
             dut_dyn.cov_state_00, dut_dyn.cov_state_01, dut_dyn.cov_state_10, dut_dyn.cov_state_11);
    $display("COVERAGE: sat_up=%0d sat_dn=%0d btb_hit=%0d btb_miss=%0d btb_overwrite=%0d",
             dut_dyn.cov_sat_up, dut_dyn.cov_sat_dn, dut_dyn.cov_btb_hit, dut_dyn.cov_btb_miss, dut_dyn.cov_btb_overwrite);
    $finish;
  end
endmodule
