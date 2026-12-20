// ============================================================
// branch_predictor.sv — Phase 2 (Person 4) + Bonus Coverage
// 2-Bit Saturating Counter BHT + Direct-Mapped BTB
// ============================================================
module branch_predictor #(
    parameter int ENTRIES           = 64,
    parameter bit ENABLE_DYNAMIC_BP = 1'b1
)(
    input  logic        clk,
    input  logic        rst_n,

    // Fetch-stage prediction query (combinational)
    input  logic [31:0] fetch_pc,
    output logic        pred_taken,
    output logic [31:0] pred_target,

    // Execute-stage resolution update (synchronous)
    input  logic        update_en,
    input  logic [31:0] update_pc,
    input  logic        update_taken,
    input  logic [31:0] update_target
);

  localparam int IDX_BITS = $clog2(ENTRIES);
  localparam int TAG_BITS = 32 - IDX_BITS - 2;

  // BHT & BTB storage arrays
  logic [1:0]          bht        [0:ENTRIES-1];
  logic                btb_valid  [0:ENTRIES-1];
  logic [TAG_BITS-1:0] btb_tag    [0:ENTRIES-1];
  logic [31:0]         btb_target [0:ENTRIES-1];

  // Index & Tag extraction (word-aligned PC[1:0] ignored)
  logic [IDX_BITS-1:0] fetch_idx,  update_idx;
  logic [TAG_BITS-1:0] fetch_tag,  update_tag;

  assign fetch_idx  = fetch_pc[IDX_BITS+1:2];
  assign fetch_tag  = fetch_pc[31:IDX_BITS+2];
  assign update_idx = update_pc[IDX_BITS+1:2];
  assign update_tag = update_pc[31:IDX_BITS+2];

  // Combinational Lookup in IF stage
  logic btb_hit;
  assign btb_hit = btb_valid[fetch_idx] && (btb_tag[fetch_idx] == fetch_tag);

  always_comb begin
    if (ENABLE_DYNAMIC_BP && btb_hit && bht[fetch_idx][1]) begin
      pred_taken  = 1'b1;
      pred_target = btb_target[fetch_idx];
    end else begin
      pred_taken  = 1'b0;
      pred_target = fetch_pc + 32'd4;
    end
  end

  // Synchronous Update from EX stage (Async Active-Low Reset for Verilator)
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < ENTRIES; i++) begin
        bht[i]        <= 2'b01; // Weakly Not-Taken on reset
        btb_valid[i]  <= 1'b0;
        btb_tag[i]    <= '0;
        btb_target[i] <= 32'd0;
      end
    end else if (update_en) begin
      // Update 2-bit saturating counter
      if (update_taken) begin
        if (bht[update_idx] != 2'b11)
          bht[update_idx] <= bht[update_idx] + 2'd1;
      end else begin
        if (bht[update_idx] != 2'b00)
          bht[update_idx] <= bht[update_idx] - 2'd1;
      end

      // Update BTB on taken branch (only aligned targets)
      if (update_taken && (update_target[1:0] == 2'b00)) begin
        btb_valid[update_idx]  <= 1'b1;
        btb_tag[update_idx]    <= update_tag;
        btb_target[update_idx] <= update_target;
      end
    end
  end

  // ===== BONUS: Branch Prediction Functional Coverage =====
`ifndef SYNTHESIS
  int cov_state_00, cov_state_01, cov_state_10, cov_state_11;
  int cov_sat_up, cov_sat_dn;
  int cov_btb_hit, cov_btb_miss, cov_btb_overwrite;
  int cov_update_taken, cov_update_not_taken;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cov_state_00         <= 0;
      cov_state_01         <= 0;
      cov_state_10         <= 0;
      cov_state_11         <= 0;
      cov_sat_up           <= 0;
      cov_sat_dn           <= 0;
      cov_btb_hit          <= 0;
      cov_btb_miss         <= 0;
      cov_btb_overwrite    <= 0;
      cov_update_taken     <= 0;
      cov_update_not_taken <= 0;
    end else if (update_en) begin
      unique case (bht[update_idx])
        2'b00: cov_state_00 <= cov_state_00 + 1;
        2'b01: cov_state_01 <= cov_state_01 + 1;
        2'b10: cov_state_10 <= cov_state_10 + 1;
        2'b11: cov_state_11 <= cov_state_11 + 1;
      endcase

      if (update_taken && (bht[update_idx] == 2'b11))
        cov_sat_up <= cov_sat_up + 1;
      if (!update_taken && (bht[update_idx] == 2'b00))
        cov_sat_dn <= cov_sat_dn + 1;

      if (update_taken) cov_update_taken     <= cov_update_taken + 1;
      else              cov_update_not_taken <= cov_update_not_taken + 1;

      if (btb_valid[update_idx] && (btb_tag[update_idx] == update_tag)) begin
        cov_btb_hit <= cov_btb_hit + 1;
      end else begin
        cov_btb_miss <= cov_btb_miss + 1;
        if (btb_valid[update_idx] && update_taken && (update_target[1:0] == 2'b00))
          cov_btb_overwrite <= cov_btb_overwrite + 1;
      end
    end
  end
`endif

endmodule : branch_predictor
