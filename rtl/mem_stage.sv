// ============================================================
// mem_stage.sv — Data memory stage (Phase 3).
//
// USE_TLB = 1   :  pipeline -> tlb -> (cache | slow_mem)
// USE_TLB = 0   :  pipeline -> [walk delay] -> (cache | slow_mem)
//   * TLB_WALK_LATENCY = 0 with USE_TLB = 0 => zero translation cost.
//   * TLB_WALK_LATENCY > 0 with USE_TLB = 0 => always-walk baseline.
//
// USE_CACHE = 1 :  ... -> cache -> slow_mem(dmem)
// USE_CACHE = 0 :  ... ->          slow_mem(dmem)   (baseline)
//
// MEM_LATENCY = 1 with USE_CACHE = 0 and USE_TLB = 0, TLB_WALK_LATENCY = 0
// is the old "ideal memory" (no stalls at all).
//
// mem_stall = 1 while the request in MEM is not finished yet
// (waiting for TLB translation or cache/memory). The pipeline must
// freeze (see core_top) until it drops.
// ============================================================
module mem_stage import rv32i_pkg::*; #(
    parameter int USE_CACHE        = 1,
    parameter int MEM_LATENCY      = 8,
    parameter int MEM_BURST        = 1,
    parameter int USE_TLB          = 1,
    parameter int TLB_ENTRIES      = 4,
    parameter int TLB_PAGE_BITS    = 10,
    parameter int TLB_WALK_LATENCY = 4
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        valid,        // instruction in MEM is real and not trapping
    input  ctrl_t       ctrl,
    input  logic [31:0] alu_result,   // Byte virtual address
    input  logic [31:0] store_data,
    output logic [31:0] mem_rdata,
    output logic        mem_stall,

    // Cache statistics (all 0 when USE_CACHE = 0)
    output logic [31:0] ld_hit_cnt,
    output logic [31:0] ld_miss_cnt,
    output logic [31:0] st_hit_cnt,
    output logic [31:0] st_miss_cnt,

    // TLB statistics (all 0 when USE_TLB = 0 & TLB_WALK_LATENCY = 0)
    output logic [31:0] tlb_hit_cnt,
    output logic [31:0] tlb_miss_cnt,
    output logic        tlb_stall
);

  logic        req_valid;
  logic        tlb_ready;
  logic        tlb_hit;
  logic [31:0] paddr;
  logic        mem_ready;
  logic        cache_req_valid;

  assign req_valid       = valid && (ctrl.mem_read || ctrl.mem_write);
  assign cache_req_valid = req_valid && tlb_ready;
  assign tlb_stall       = req_valid && !tlb_ready;
  assign mem_stall       = req_valid && (!tlb_ready || !mem_ready);

  // ---------------- TLB / address translation ----------------
  generate
    if (USE_TLB != 0) begin : g_tlb
      logic [2:0] unused_perm;
      logic       unused_perm_ok;

      tlb #(
          .ENTRIES     (TLB_ENTRIES),
          .PAGE_BITS   (TLB_PAGE_BITS),
          .WALK_LATENCY(TLB_WALK_LATENCY)
      ) tlb_inst (
          .clk             (clk),
          .rst_n           (rst_n),
          .req_valid       (req_valid),
          .req_we          (ctrl.mem_write),
          .vaddr           (alu_result),
          .downstream_ready(mem_ready),
          .tlb_hit         (tlb_hit),
          .tlb_ready       (tlb_ready),
          .paddr           (paddr),
          .resp_perm       (unused_perm),
          .perm_ok         (unused_perm_ok),
          .pt_we           (1'b0),
          .pt_wvpn         ('0),
          .pt_wppn         ('0),
          .pt_wperm        (3'b111),
          .hit_cnt         (tlb_hit_cnt),
          .miss_cnt        (tlb_miss_cnt)
      );
    end else if (TLB_WALK_LATENCY == 0) begin : g_notlb_ideal
      // Ideal zero-cost identity translation
      assign tlb_hit      = 1'b0;
      assign tlb_ready    = 1'b1;
      assign paddr        = alu_result;
      assign tlb_hit_cnt  = 32'd0;
      assign tlb_miss_cnt = 32'd0;
    end else begin : g_notlb_walk
      // Always-walk baseline: every memory access pays TLB_WALK_LATENCY cycles
      // and then proceeds with tlb_ready held high until mem_ready completes.
      localparam int W_W = $clog2(TLB_WALK_LATENCY + 1);
      localparam logic [W_W-1:0] W_MAX = W_W'(TLB_WALK_LATENCY);

      logic [W_W-1:0] walk_cnt_q;
      logic [31:0]    walk_miss_q;
      logic           walk_counted_q;

      assign tlb_hit      = 1'b0;
      assign tlb_ready    = (walk_cnt_q == W_MAX);
      assign paddr        = alu_result;
      assign tlb_hit_cnt  = 32'd0;
      assign tlb_miss_cnt = walk_miss_q;

      always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
          walk_cnt_q     <= '0;
          walk_miss_q    <= 32'd0;
          walk_counted_q <= 1'b0;
        end else if (!req_valid) begin
          walk_cnt_q     <= '0;
          walk_counted_q <= 1'b0;
        end else if (walk_cnt_q < W_MAX) begin
          walk_cnt_q <= walk_cnt_q + W_W'(1);
          if (!walk_counted_q) begin
            walk_miss_q    <= walk_miss_q + 32'd1;
            walk_counted_q <= 1'b1;
          end
        end else if (mem_ready) begin
          // Request finished downstream: reset counter for next access
          walk_cnt_q     <= '0;
          walk_counted_q <= 1'b0;
        end
      end
    end
  endgenerate

  // ---------------- Data cache / backing memory ----------------
  generate
    if (USE_CACHE != 0) begin : g_cache
      logic        m_valid, m_we, m_ready;
      logic [31:0] m_addr, m_wdata, m_rdata;
      logic [1:0]  m_size;
      logic        c_ready;

      cache #(.NUM_SETS(16), .BLOCK_SIZE(16), .ASSOC(1)) cache_inst (
          .clk           (clk),
          .rst_n         (rst_n),
          .req_valid     (cache_req_valid),
          .req_we        (ctrl.mem_write),
          .req_addr      (paddr),
          .req_wdata     (store_data),
          .req_size      (ctrl.mem_size),
          .req_unsigned  (ctrl.mem_unsigned),
          .resp_rdata    (mem_rdata),
          .resp_ready    (c_ready),
          .mem_req_valid (m_valid),
          .mem_req_we    (m_we),
          .mem_req_addr  (m_addr),
          .mem_req_wdata (m_wdata),
          .mem_req_size  (m_size),
          .mem_resp_rdata(m_rdata),
          .mem_resp_ready(m_ready),
          .load_hit_cnt  (ld_hit_cnt),
          .load_miss_cnt (ld_miss_cnt),
          .store_hit_cnt (st_hit_cnt),
          .store_miss_cnt(st_miss_cnt)
      );

      slow_mem #(.LATENCY(MEM_LATENCY), .BURST_LATENCY(MEM_BURST), .BYTES(16384)) slow_mem_inst (
          .clk         (clk),
          .rst_n       (rst_n),
          .req_valid   (m_valid),
          .req_we      (m_we),
          .req_addr    (m_addr),
          .req_wdata   (m_wdata),
          .req_size    (m_size),
          .req_unsigned(1'b0),
          .resp_rdata  (m_rdata),
          .resp_ready  (m_ready)
      );

      assign mem_ready = c_ready;

`ifndef SYNTHESIS
      // BONUS (Person 5), A7: the cache is always coherent with memory.
      // Write-through means every valid cache word must equal the word in memory.
      always_ff @(posedge clk or negedge rst_n) begin
        if (rst_n) begin
          for (int s = 0; s < 16; s++) begin
            if (cache_inst.valid_arr[s]) begin
              for (int w = 0; w < 4; w++) begin
                logic [31:0] a, m;
                a = {cache_inst.tag_arr[s], 4'(s), 2'(w), 2'b00};
                m = {slow_mem_inst.dmem_inst.mem[a[13:0] + 14'd3], slow_mem_inst.dmem_inst.mem[a[13:0] + 14'd2],
                     slow_mem_inst.dmem_inst.mem[a[13:0] + 14'd1], slow_mem_inst.dmem_inst.mem[a[13:0]]};
                assert (cache_inst.data_arr[s][w] == m)
                  else $error("[P5 ASSERT A7] cache set %0d word %0d (addr %08h) = %08h but memory has %08h",
                              s, w, a, cache_inst.data_arr[s][w], m);
              end
            end
          end
        end
      end
`endif
    end else begin : g_nocache
      logic s_ready;

      slow_mem #(.LATENCY(MEM_LATENCY), .BURST_LATENCY(MEM_BURST), .BYTES(16384)) slow_mem_inst (
          .clk         (clk),
          .rst_n       (rst_n),
          .req_valid   (cache_req_valid),
          .req_we      (ctrl.mem_write),
          .req_addr    (paddr),
          .req_wdata   (store_data),
          .req_size    (ctrl.mem_size),
          .req_unsigned(ctrl.mem_unsigned),
          .resp_rdata  (mem_rdata),
          .resp_ready  (s_ready)
      );

      assign mem_ready   = s_ready;
      assign ld_hit_cnt  = 32'd0;
      assign ld_miss_cnt = 32'd0;
      assign st_hit_cnt  = 32'd0;
      assign st_miss_cnt = 32'd0;
    end
  endgenerate

endmodule : mem_stage
