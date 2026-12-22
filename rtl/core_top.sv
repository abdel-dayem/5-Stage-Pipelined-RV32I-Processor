// ============================================================
// core_top.sv — 5-stage in-order RV32I pipeline top level.
// Phase 2 (Person 4): Integrated 2-bit BHT + BTB branch predictor.
//
// Retirement is observed by tb/tb_core.sv via hierarchical
// references into the MEM/WB registers (memwb_*_q). Do not
// rename those signals without updating tb/tb_core.sv.
// ============================================================
module core_top import rv32i_pkg::*; #(
    parameter bit ENABLE_DYNAMIC_BP = 1'b1,
    parameter int USE_CACHE         = 1,     // Phase 3: data cache on(1)/off(0)
    parameter int MEM_LATENCY       = 8,     // backing memory latency (1 = ideal)
    parameter int MEM_BURST         = 1,     // latency of the following words of a line fill
    parameter int USE_TLB           = 1,     // Phase 3: data TLB on(1)/off(0)
    parameter int TLB_ENTRIES       = 4,     // Phase 3: fully-associative TLB entries (4..8)
    parameter int TLB_PAGE_BITS     = 10,    // Phase 3: 10 => 1 KB pages for 16 KB dmem
    parameter int TLB_WALK_LATENCY  = 4      // Phase 3: page table walk latency (cycles)
)(
    input logic clk,
    input logic rst_n
);

  // ================= IF =================
  logic [31:0] if_pc, if_instr;
  logic        stall_if, stall_id, bubble_ex;
  logic        jump_taken_ex;
  logic [31:0] jump_target_ex;

  // Dynamic branch prediction signals
  logic        if_pred_taken;
  logic [31:0] if_pred_target;
  logic        bp_update_en;
  logic        mispredict_ex;
  logic [31:0] recover_target_ex;

  // ---- Phase 2: exception / redirect plumbing ----
  localparam logic [31:0] TRAP_VECTOR = 32'h0000_0100;
  logic        trap_mem;          // precise exception in MEM (driven in the MEM section)
  // Phase 3: the MEM stage is waiting for memory (cache miss / slow store).
  // While it is 1 everything up to and including MEM is frozen and MEM/WB gets a bubble.
  logic        mem_stall;
  logic [31:0] ex_rs1_fwd, ex_rs2_fwd;   // EX operands after forwarding
  logic [31:0] mem_ld_hit_cnt, mem_ld_miss_cnt, mem_st_hit_cnt, mem_st_miss_cnt;
  logic [31:0] mem_tlb_hit_cnt, mem_tlb_miss_cnt;
  logic        mem_tlb_stall;
  logic        redirect_valid;    // MEM trap OR EX mispredict/misaligned -> redirect PC, flush front end
  logic [31:0] redirect_target;
  // Misaligned jump/branch target (no C extension: target[1:0] must be 00).
  // Kept independent of mispredict so misaligned BTB targets still trap.
  logic        ex_target_misaligned;
  assign ex_target_misaligned = jump_taken_ex && (jump_target_ex[1:0] != 2'b00);
  // An EX redirect is ignored while MEM is stalled: the EX instruction is frozen
  // and will redirect when the stall ends. (trap_mem and mem_stall never overlap.)
  assign redirect_valid       = trap_mem || ((mispredict_ex || ex_target_misaligned) && !mem_stall);
  assign redirect_target      = (trap_mem || ex_target_misaligned) ? TRAP_VECTOR : recover_target_ex;

  branch_predictor #(
      .ENTRIES          (64),
      .ENABLE_DYNAMIC_BP(ENABLE_DYNAMIC_BP)
  ) bp_inst (
      .clk          (clk),
      .rst_n        (rst_n),
      .fetch_pc     (if_pc),
      .pred_taken   (if_pred_taken),
      .pred_target  (if_pred_target),
      .update_en    (bp_update_en),
      .update_pc    (idex_pc_q),
      .update_taken (jump_taken_ex),
      .update_target(jump_target_ex)
  );

  if_stage if_stage_inst (
      .clk           (clk),
      .rst_n         (rst_n),
      .stall         (stall_if || mem_stall),
      .pc_sel_jump   (redirect_valid),
      .pc_jump_target(redirect_target),
      .pred_taken    (if_pred_taken),
      .pred_target   (if_pred_target),
      .pc_out        (if_pc),
      .instr_out     (if_instr)
  );

  // ============== IF/ID register ==============
  logic        ifid_valid_q;
  logic [31:0] ifid_pc_q, ifid_instr_q;
  logic        ifid_pred_taken_q;
  logic [31:0] ifid_pred_target_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ifid_valid_q       <= 1'b0;
      ifid_pc_q          <= 32'd0;
      ifid_instr_q       <= 32'h0000_0013; // NOP
      ifid_pred_taken_q  <= 1'b0;
      ifid_pred_target_q <= 32'd0;
    end else if (redirect_valid) begin
      ifid_valid_q       <= 1'b0;
      ifid_pc_q          <= 32'd0;
      ifid_instr_q       <= 32'h0000_0013;
      ifid_pred_taken_q  <= 1'b0;
      ifid_pred_target_q <= 32'd0;
    end else if (!(stall_id || mem_stall)) begin
      ifid_valid_q       <= 1'b1;
      ifid_pc_q          <= if_pc;
      ifid_instr_q       <= if_instr;
      ifid_pred_taken_q  <= if_pred_taken;
      ifid_pred_target_q <= if_pred_target;
    end
  end

  // ================= ID =================
  logic [4:0]  id_rs1_addr, id_rs2_addr, id_rd_addr;
  logic [31:0] id_rs1_data, id_rs2_data, id_imm;
  ctrl_t       id_ctrl;

  logic [4:0]  wb_rd_addr;
  logic [31:0] wb_rd_data;
  logic        wb_rd_we;

  id_stage id_stage_inst (
      .clk       (clk),
      .instr     (ifid_instr_q),
      .wb_rd_addr(wb_rd_addr),
      .wb_rd_data(wb_rd_data),
      .wb_rd_we  (wb_rd_we),
      .rs1_addr  (id_rs1_addr),
      .rs2_addr  (id_rs2_addr),
      .rd_addr   (id_rd_addr),
      .rs1_data  (id_rs1_data),
      .rs2_data  (id_rs2_data),
      .imm       (id_imm),
      .ctrl      (id_ctrl)
  );

  // ============== ID/EX register ==============
  logic        idex_valid_q;
  logic [31:0] idex_pc_q, idex_rs1_q, idex_rs2_q, idex_imm_q;
  logic [4:0]  idex_rs1_addr_q, idex_rs2_addr_q, idex_rd_addr_q;
  ctrl_t       idex_ctrl_q;
  logic        idex_pred_taken_q;
  logic [31:0] idex_pred_target_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      idex_valid_q       <= 1'b0;
      idex_ctrl_q        <= '0;
      idex_pc_q          <= 32'd0;
      idex_rs1_q         <= 32'd0;
      idex_rs2_q         <= 32'd0;
      idex_imm_q         <= 32'd0;
      idex_rs1_addr_q    <= 5'd0;
      idex_rs2_addr_q    <= 5'd0;
      idex_rd_addr_q     <= 5'd0;
      idex_pred_taken_q  <= 1'b0;
      idex_pred_target_q <= 32'd0;
    end else if (mem_stall) begin
      // Freeze ID/EX, but keep the operands AFTER forwarding. Otherwise a value that was
      // being forwarded from MEM/WB would be lost once MEM/WB turns into a bubble.
      idex_rs1_q         <= ex_rs1_fwd;
      idex_rs2_q         <= ex_rs2_fwd;
    end else if (redirect_valid || bubble_ex) begin
      idex_valid_q       <= 1'b0;
      idex_ctrl_q        <= '0;
      idex_pc_q          <= 32'd0;
      idex_rs1_q         <= 32'd0;
      idex_rs2_q         <= 32'd0;
      idex_imm_q         <= 32'd0;
      idex_rs1_addr_q    <= 5'd0;
      idex_rs2_addr_q    <= 5'd0;
      idex_rd_addr_q     <= 5'd0;
      idex_pred_taken_q  <= 1'b0;
      idex_pred_target_q <= 32'd0;
    end else begin
      idex_valid_q       <= ifid_valid_q;
      idex_ctrl_q        <= ifid_valid_q ? id_ctrl : '0;
      idex_pc_q          <= ifid_pc_q;
      idex_rs1_q         <= id_rs1_data;
      idex_rs2_q         <= id_rs2_data;
      idex_imm_q         <= id_imm;
      idex_rs1_addr_q    <= id_rs1_addr;
      idex_rs2_addr_q    <= id_rs2_addr;
      idex_rd_addr_q     <= id_rd_addr;
      idex_pred_taken_q  <= ifid_pred_taken_q;
      idex_pred_target_q <= ifid_pred_target_q;
    end
  end

  // ================= EX =================
  logic [31:0] ex_alu_result, ex_store_data;
  logic [1:0]  fwd_a_sel, fwd_b_sel;
  logic [31:0] exmem_alu_result_q, exmem_pc4_q, exmem_fwd_data, memwb_wb_data_q;
  ctrl_t       exmem_ctrl_q;

  // Forward PC+4 for JAL/JALR, otherwise ALU result
  assign exmem_fwd_data = (exmem_ctrl_q.wb_sel == WB_PC4) ? exmem_pc4_q : exmem_alu_result_q;

  ex_stage ex_stage_inst (
      .ctrl          (idex_ctrl_q),
      .pc            (idex_pc_q),
      .rs1_data      (idex_rs1_q),
      .rs2_data      (idex_rs2_q),
      .imm           (idex_imm_q),
      .fwd_a_sel     (fwd_a_sel),
      .fwd_b_sel     (fwd_b_sel),
      .fwd_exmem_data(exmem_fwd_data),
      .fwd_memwb_data(memwb_wb_data_q),
      .alu_result    (ex_alu_result),
      .store_data    (ex_store_data),
      .jump_target   (jump_target_ex),
      .jump_taken    (jump_taken_ex),
      .rs1_fwd_out   (ex_rs1_fwd),
      .rs2_fwd_out   (ex_rs2_fwd)
  );

  // Branch prediction update & misprediction detection in EX
  assign bp_update_en = idex_valid_q && idex_ctrl_q.is_branch && !trap_mem && !mem_stall;
  assign mispredict_ex = idex_valid_q && (
                           (jump_taken_ex != idex_pred_taken_q) ||
                           (jump_taken_ex && (jump_target_ex != idex_pred_target_q))
                         );
  assign recover_target_ex = jump_taken_ex ? jump_target_ex : (idex_pc_q + 32'd4);

  // ============== EX/MEM register ==============
  logic        exmem_valid_q;
  logic [31:0] exmem_store_data_q;
  logic [4:0]  exmem_rd_addr_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      exmem_valid_q      <= 1'b0;
      exmem_ctrl_q       <= '0;
      exmem_alu_result_q <= 32'd0;
      exmem_store_data_q <= 32'd0;
      exmem_pc4_q        <= 32'd0;
      exmem_rd_addr_q    <= 5'd0;
    end else if (trap_mem) begin
      exmem_valid_q      <= 1'b0;
      exmem_ctrl_q       <= '0;
      exmem_alu_result_q <= 32'd0;
      exmem_store_data_q <= 32'd0;
      exmem_pc4_q        <= 32'd0;
      exmem_rd_addr_q    <= 5'd0;
    end else if (mem_stall) begin
      // hold: the instruction in MEM is still waiting for memory
    end else begin
      exmem_valid_q      <= idex_valid_q;
      exmem_ctrl_q       <= idex_ctrl_q;
      exmem_alu_result_q <= ex_alu_result;
      exmem_store_data_q <= ex_store_data;
      exmem_pc4_q        <= idex_pc_q + 32'd4;
      exmem_rd_addr_q    <= idex_rd_addr_q;
    end
  end

  // ================= MEM =================
  logic [31:0] mem_rdata;

  // ---------- Precise exception detection (MEM stage) ----------
  logic        mem_misaligned, exc_illegal, exc_ecall, exc_ld_mis, exc_st_mis;
  logic [31:0] trap_cause, mepc_q, mcause_q;

  assign mem_misaligned = ((exmem_ctrl_q.mem_size == 2'b01) &&  exmem_alu_result_q[0])
                       || ((exmem_ctrl_q.mem_size == 2'b10) && (exmem_alu_result_q[1:0] != 2'b00));
  assign exc_illegal = exmem_valid_q && exmem_ctrl_q.illegal;
  assign exc_ecall   = exmem_valid_q && exmem_ctrl_q.is_ecall;
  assign exc_ld_mis  = exmem_valid_q && exmem_ctrl_q.mem_read  && mem_misaligned;
  assign exc_st_mis  = exmem_valid_q && exmem_ctrl_q.mem_write && mem_misaligned;
  assign trap_mem    = exc_illegal || exc_ecall || exc_ld_mis || exc_st_mis;

  always_comb begin
    if      (exc_illegal) trap_cause = 32'd2;
    else if (exc_ecall)   trap_cause = 32'd11;
    else if (exc_ld_mis)  trap_cause = 32'd4;
    else                  trap_cause = 32'd6;
  end

  // Debug-only trap CSRs (visible in GTKWave; not architecturally readable)
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mepc_q   <= 32'd0;
      mcause_q <= 32'd0;
    end else if (trap_mem) begin
      mepc_q   <= exmem_pc4_q - 32'd4;
      mcause_q <= trap_cause;
    end else if (ex_target_misaligned) begin
      mepc_q   <= jump_target_ex;
      mcause_q <= 32'd0;
    end
  end

  mem_stage #(
      .USE_CACHE       (USE_CACHE),
      .MEM_LATENCY     (MEM_LATENCY),
      .MEM_BURST       (MEM_BURST),
      .USE_TLB         (USE_TLB),
      .TLB_ENTRIES     (TLB_ENTRIES),
      .TLB_PAGE_BITS   (TLB_PAGE_BITS),
      .TLB_WALK_LATENCY(TLB_WALK_LATENCY)
  ) mem_stage_inst (
      .clk         (clk),
      .rst_n       (rst_n),
      .valid       (exmem_valid_q && !trap_mem),
      .ctrl        (exmem_ctrl_q),
      .alu_result  (exmem_alu_result_q),
      .store_data  (exmem_store_data_q),
      .mem_rdata   (mem_rdata),
      .mem_stall   (mem_stall),
      .ld_hit_cnt  (mem_ld_hit_cnt),
      .ld_miss_cnt (mem_ld_miss_cnt),
      .st_hit_cnt  (mem_st_hit_cnt),
      .st_miss_cnt (mem_st_miss_cnt),
      .tlb_hit_cnt (mem_tlb_hit_cnt),
      .tlb_miss_cnt(mem_tlb_miss_cnt),
      .tlb_stall   (mem_tlb_stall)
  );

  // ============== MEM/WB register ==============
  logic        memwb_valid_q;
  ctrl_t       memwb_ctrl_q;
  logic [31:0] memwb_alu_result_q, memwb_mem_rdata_q, memwb_pc4_q;
  logic [31:0] memwb_store_addr_q, memwb_store_data_q;
  logic [4:0]  memwb_rd_addr_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      memwb_valid_q       <= 1'b0;
      memwb_ctrl_q        <= '0;
      memwb_alu_result_q  <= 32'd0;
      memwb_mem_rdata_q   <= 32'd0;
      memwb_pc4_q         <= 32'd0;
      memwb_rd_addr_q     <= 5'd0;
      memwb_store_addr_q  <= 32'd0;
      memwb_store_data_q  <= 32'd0;
    end else if (mem_stall) begin
      // The MEM instruction has not finished: send a bubble down the pipe.
      memwb_valid_q       <= 1'b0;
      memwb_ctrl_q        <= '0;
    end else begin
      memwb_valid_q       <= exmem_valid_q && !trap_mem;
      memwb_ctrl_q        <= exmem_ctrl_q;
      memwb_alu_result_q  <= exmem_alu_result_q;
      memwb_mem_rdata_q   <= mem_rdata;
      memwb_pc4_q         <= exmem_pc4_q;
      memwb_rd_addr_q     <= exmem_rd_addr_q;
      memwb_store_addr_q  <= exmem_alu_result_q;
      memwb_store_data_q  <= exmem_store_data_q;
    end
  end

  // ================= WB =================
  wb_stage wb_stage_inst (
      .ctrl      (memwb_ctrl_q),
      .alu_result(memwb_alu_result_q),
      .mem_rdata (memwb_mem_rdata_q),
      .pc_plus4  (memwb_pc4_q),
      .wb_data   (memwb_wb_data_q)
  );

  assign wb_rd_addr = memwb_rd_addr_q;
  assign wb_rd_data = memwb_wb_data_q;
  assign wb_rd_we   = memwb_valid_q && memwb_ctrl_q.reg_write;

  // ================= Hazard Unit =================
  hazard_unit hazard_unit_inst (
      .id_rs1_addr    (id_rs1_addr),
      .id_rs2_addr    (id_rs2_addr),
      .idex_rs1_addr  (idex_rs1_addr_q),
      .idex_rs2_addr  (idex_rs2_addr_q),
      .idex_rd_addr   (idex_rd_addr_q),
      .idex_mem_read  (idex_valid_q && idex_ctrl_q.mem_read),
      .exmem_rd_addr  (exmem_rd_addr_q),
      .exmem_reg_write(exmem_valid_q && exmem_ctrl_q.reg_write),
      .memwb_rd_addr  (memwb_rd_addr_q),
      .memwb_reg_write(memwb_valid_q && memwb_ctrl_q.reg_write),
      .fwd_a_sel      (fwd_a_sel),
      .fwd_b_sel      (fwd_b_sel),
      .stall_if       (stall_if),
      .stall_id       (stall_id),
      .bubble_ex      (bubble_ex)
  );

  // ===== PERSON 2 (BONUS): Forwarding Assertions =====
`ifndef SYNTHESIS
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      // Held in reset: assertions disabled
    end else begin
      // A1: x0 protection — never forward to or from x0
      assert (fwd_a_sel == 2'b00 || idex_rs1_addr_q != 5'd0)
        else $error("[P2 ASSERT A1] fwd_a_sel=%b attempted to forward into x0", fwd_a_sel);
      assert (fwd_b_sel == 2'b00 || idex_rs2_addr_q != 5'd0)
        else $error("[P2 ASSERT A1] fwd_b_sel=%b attempted to forward into x0", fwd_b_sel);
      assert (fwd_a_sel != 2'b01 || exmem_rd_addr_q != 5'd0)
        else $error("[P2 ASSERT A1] EX/MEM forwarding to rs1 from x0");
      assert (fwd_b_sel != 2'b01 || exmem_rd_addr_q != 5'd0)
        else $error("[P2 ASSERT A1] EX/MEM forwarding to rs2 from x0");
      assert (fwd_a_sel != 2'b10 || memwb_rd_addr_q != 5'd0)
        else $error("[P2 ASSERT A1] MEM/WB forwarding to rs1 from x0");
      assert (fwd_b_sel != 2'b10 || memwb_rd_addr_q != 5'd0)
        else $error("[P2 ASSERT A1] MEM/WB forwarding to rs2 from x0");

      // A2: No forwarding from squashed/invalid or non-writing pipeline slots
      assert ((fwd_a_sel != 2'b01 && fwd_b_sel != 2'b01) || (exmem_valid_q && exmem_ctrl_q.reg_write))
        else $error("[P2 ASSERT A2] EX/MEM forwarding from invalid or non-writing slot");
      assert ((fwd_a_sel != 2'b10 && fwd_b_sel != 2'b10) || (memwb_valid_q && memwb_ctrl_q.reg_write))
        else $error("[P2 ASSERT A2] MEM/WB forwarding from invalid or non-writing slot");

      // A3: Legal forwarding select encoding (2'b11 is unused/illegal)
      assert (fwd_a_sel != 2'b11 && fwd_b_sel != 2'b11)
        else $error("[P2 ASSERT A3] Illegal forwarding select encoding (a=%b, b=%b)", fwd_a_sel, fwd_b_sel);

      // A4: Priority — EX/MEM must always beat MEM/WB on matching rd != 0
      if (exmem_valid_q && exmem_ctrl_q.reg_write && (exmem_rd_addr_q != 5'd0)) begin
        assert ((exmem_rd_addr_q != idex_rs1_addr_q) || (fwd_a_sel == 2'b01))
          else $error("[P2 ASSERT A4] EX/MEM priority violated on rs1 (fwd_a_sel=%b)", fwd_a_sel);
        assert ((exmem_rd_addr_q != idex_rs2_addr_q) || (fwd_b_sel == 2'b01))
          else $error("[P2 ASSERT A4] EX/MEM priority violated on rs2 (fwd_b_sel=%b)", fwd_b_sel);
      end

      // A5: Load-use safety — never forward from a load in EX/MEM to a valid EX instruction
      if (idex_valid_q && exmem_valid_q && exmem_ctrl_q.mem_read) begin
        assert (fwd_a_sel != 2'b01 && fwd_b_sel != 2'b01)
          else $error("[P2 ASSERT A5] Illegal EX/MEM forwarding from load (a=%b, b=%b)", fwd_a_sel, fwd_b_sel);
      end
    end
  end

  // ===== PERSON 2 (BONUS): Hazard Functional Coverage (cover property) =====
  // Collected with `--coverage`; run `make hazard_cov` (uses sw/cov_report.py --module core_top).
  logic p2_cov_en_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) p2_cov_en_q <= 1'b0;
    else        p2_cov_en_q <= 1'b1;
  end

  logic p2_cov_active;
  assign p2_cov_active = p2_cov_en_q && !mem_stall;

  // 1) Forwarding paths (no-fwd, EX/MEM, MEM/WB, simultaneous both & mixed)
  cov_haz_no_fwd:          cover property (@(posedge clk) p2_cov_active && idex_valid_q && (fwd_a_sel == 2'b00) && (fwd_b_sel == 2'b00));
  cov_haz_fwd_exmem_rs1:   cover property (@(posedge clk) p2_cov_active && idex_valid_q && (fwd_a_sel == 2'b01));
  cov_haz_fwd_exmem_rs2:   cover property (@(posedge clk) p2_cov_active && idex_valid_q && (fwd_b_sel == 2'b01));
  cov_haz_fwd_memwb_rs1:   cover property (@(posedge clk) p2_cov_active && idex_valid_q && (fwd_a_sel == 2'b10));
  cov_haz_fwd_memwb_rs2:   cover property (@(posedge clk) p2_cov_active && idex_valid_q && (fwd_b_sel == 2'b10));
  cov_haz_fwd_both_exmem:  cover property (@(posedge clk) p2_cov_active && idex_valid_q && (fwd_a_sel == 2'b01) && (fwd_b_sel == 2'b01));
  cov_haz_fwd_both_memwb:  cover property (@(posedge clk) p2_cov_active && idex_valid_q && (fwd_a_sel == 2'b10) && (fwd_b_sel == 2'b10));
  cov_haz_fwd_mixed:       cover property (@(posedge clk) p2_cov_active && idex_valid_q &&
                                           (((fwd_a_sel == 2'b01) && (fwd_b_sel == 2'b10)) ||
                                            ((fwd_a_sel == 2'b10) && (fwd_b_sel == 2'b01))));

  // 2) Double RAW hazard priority (EX/MEM beats MEM/WB on same rd != 0)
  cov_haz_priority_rs1:    cover property (@(posedge clk) p2_cov_active && idex_valid_q &&
                                           exmem_valid_q && exmem_ctrl_q.reg_write &&
                                           memwb_valid_q && memwb_ctrl_q.reg_write &&
                                           (exmem_rd_addr_q != 5'd0) &&
                                           (exmem_rd_addr_q == memwb_rd_addr_q) &&
                                           (exmem_rd_addr_q == idex_rs1_addr_q) && (fwd_a_sel == 2'b01));
  cov_haz_priority_rs2:    cover property (@(posedge clk) p2_cov_active && idex_valid_q &&
                                           exmem_valid_q && exmem_ctrl_q.reg_write &&
                                           memwb_valid_q && memwb_ctrl_q.reg_write &&
                                           (exmem_rd_addr_q != 5'd0) &&
                                           (exmem_rd_addr_q == memwb_rd_addr_q) &&
                                           (exmem_rd_addr_q == idex_rs2_addr_q) && (fwd_b_sel == 2'b01));

  // 3) x0 protection & special consumer forwarding (store data, JALR target)
  cov_haz_x0_fwd_blocked:  cover property (@(posedge clk) p2_cov_active && idex_valid_q &&
                                           ((exmem_valid_q && exmem_ctrl_q.reg_write && (exmem_rd_addr_q == 5'd0)) ||
                                            (memwb_valid_q && memwb_ctrl_q.reg_write && (memwb_rd_addr_q == 5'd0))) &&
                                           (((idex_rs1_addr_q == 5'd0) && (fwd_a_sel == 2'b00)) ||
                                            ((idex_rs2_addr_q == 5'd0) && (fwd_b_sel == 2'b00))));
  cov_haz_fwd_store_data:  cover property (@(posedge clk) p2_cov_active && idex_valid_q &&
                                           idex_ctrl_q.mem_write && (fwd_b_sel != 2'b00));
  cov_haz_fwd_jalr_target: cover property (@(posedge clk) p2_cov_active && idex_valid_q &&
                                           idex_ctrl_q.is_jump && (idex_ctrl_q.opa_sel == OP_A_RS1) && (fwd_a_sel != 2'b00));

  // 4) Load-use hazard stalling (rs1, rs2, and x0 non-stall protection)
  cov_haz_lu_stall_rs1:    cover property (@(posedge clk) p2_cov_active && stall_if && stall_id && bubble_ex &&
                                           idex_valid_q && idex_ctrl_q.mem_read && (idex_rd_addr_q == id_rs1_addr));
  cov_haz_lu_stall_rs2:    cover property (@(posedge clk) p2_cov_active && stall_if && stall_id && bubble_ex &&
                                           idex_valid_q && idex_ctrl_q.mem_read && (idex_rd_addr_q == id_rs2_addr));
  cov_haz_lu_x0_nostall:   cover property (@(posedge clk) p2_cov_active && idex_valid_q && idex_ctrl_q.mem_read &&
                                           (idex_rd_addr_q == 5'd0) && !stall_if && !bubble_ex);
`endif

  // ===== PERSON 3 (BONUS): Exception / Branch Functional Coverage (cover property) =====
  // Collected with `--coverage`; run `make exc_cov` (sw/cov_report.py --module core_top --prefix cov_exc_).
`ifndef SYNTHESIS
  logic p3_cov_en_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) p3_cov_en_q <= 1'b0;
    else        p3_cov_en_q <= 1'b1;
  end

  logic p3_cov_active;
  assign p3_cov_active = p3_cov_en_q && !mem_stall;

  // A valid branch resolves in EX this cycle (same condition as the predictor update)
  logic p3_br_res;
  assign p3_br_res = p3_cov_active && idex_valid_q && idex_ctrl_q.is_branch && !trap_mem;

  // 1) Exception causes detected in MEM
  cov_exc_cause_ecall:       cover property (@(posedge clk) p3_cov_active && trap_mem && exc_ecall);
  cov_exc_cause_illegal:     cover property (@(posedge clk) p3_cov_active && trap_mem && exc_illegal);
  cov_exc_cause_ld_misalign: cover property (@(posedge clk) p3_cov_active && trap_mem && exc_ld_mis);
  cov_exc_cause_st_misalign: cover property (@(posedge clk) p3_cov_active && trap_mem && exc_st_mis);

  // 2) Misaligned jump/branch target raised in EX (cause 0), by instruction kind
  cov_exc_target_misaligned: cover property (@(posedge clk) p3_cov_active && ex_target_misaligned);
  cov_exc_target_mis_branch: cover property (@(posedge clk) p3_cov_active && ex_target_misaligned &&
                                             idex_ctrl_q.is_branch);
  cov_exc_target_mis_jal:    cover property (@(posedge clk) p3_cov_active && ex_target_misaligned &&
                                             idex_ctrl_q.is_jump && (idex_ctrl_q.opa_sel != OP_A_RS1));
  cov_exc_target_mis_jalr:   cover property (@(posedge clk) p3_cov_active && ex_target_misaligned &&
                                             idex_ctrl_q.is_jump && (idex_ctrl_q.opa_sel == OP_A_RS1));

  // 3) Exception interactions
  cov_exc_trap_beats_ex_jump:    cover property (@(posedge clk) p3_cov_active && trap_mem && jump_taken_ex);
  cov_exc_trap_with_loaduse:     cover property (@(posedge clk) p3_cov_active && trap_mem && stall_if && stall_id);
  cov_exc_wrongpath_fault_flush: cover property (@(posedge clk) p3_cov_active && redirect_valid && !trap_mem &&
                                                 ifid_valid_q && (id_ctrl.illegal || id_ctrl.is_ecall));

  // 4) Branch outcomes per funct3 (BEQ/BNE/BLT/BGE/BLTU/BGEU), taken and not taken
  cov_exc_br_beq_taken:   cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b000 &&  jump_taken_ex);
  cov_exc_br_beq_nt:      cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b000 && !jump_taken_ex);
  cov_exc_br_bne_taken:   cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b001 &&  jump_taken_ex);
  cov_exc_br_bne_nt:      cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b001 && !jump_taken_ex);
  cov_exc_br_blt_taken:   cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b100 &&  jump_taken_ex);
  cov_exc_br_blt_nt:      cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b100 && !jump_taken_ex);
  cov_exc_br_bge_taken:   cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b101 &&  jump_taken_ex);
  cov_exc_br_bge_nt:      cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b101 && !jump_taken_ex);
  cov_exc_br_bltu_taken:  cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b110 &&  jump_taken_ex);
  cov_exc_br_bltu_nt:     cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b110 && !jump_taken_ex);
  cov_exc_br_bgeu_taken:  cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b111 &&  jump_taken_ex);
  cov_exc_br_bgeu_nt:     cover property (@(posedge clk) p3_br_res && idex_ctrl_q.branch_funct3 == 3'b111 && !jump_taken_ex);

  // 5) Branch in ID held by a load-use stall
  cov_exc_br_loaduse_stall: cover property (@(posedge clk) p3_cov_active && stall_id && ifid_valid_q && id_ctrl.is_branch);
`endif

  // ===== PERSON 5 (BONUS): memory-stall assertions =====
`ifndef SYNTHESIS
  logic mem_stall_q;
  logic [31:0] mem_stall_cnt_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mem_stall_q <= 1'b0;
    end else begin
      mem_stall_q <= mem_stall;

      // A8: an unfinished memory access must never retire: the cycle after a
      //     stall cycle MEM/WB holds a bubble (no double retirement).
      assert (!mem_stall_q || !memwb_valid_q)
        else $error("[P5 ASSERT A8] instruction retired right after a MEM stall cycle");

      // A9: a trap and a memory stall never happen together
      //     (a trapping access is never sent to the cache).
      assert (!(mem_stall && trap_mem))
        else $error("[P5 ASSERT A9] mem_stall and trap_mem in the same cycle");

      // A10: no EX redirect (misprediction) is taken while MEM is stalled:
      //      the front end must stay frozen.
      assert (!(mem_stall && redirect_valid))
        else $error("[P5 ASSERT A10] PC redirect during a MEM stall");

      // A11: bounded stall. The MEM stage must not stay stalled forever.
      assert (!mem_stall_q || !mem_stall || mem_stall_cnt_q < 32'd10000)
        else $error("[P5 ASSERT A11] MEM stalled for more than 10000 cycles");
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)         mem_stall_cnt_q <= 32'd0;
    else if (mem_stall) mem_stall_cnt_q <= mem_stall_cnt_q + 32'd1;
    else                mem_stall_cnt_q <= 32'd0;
  end
`endif

endmodule : core_top
