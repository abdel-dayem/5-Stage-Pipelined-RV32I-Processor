// ============================================================
// mem_stage.sv — Data memory stage (Phase 3).
//
// USE_CACHE = 1 :  pipeline -> cache -> slow_mem(dmem)
// USE_CACHE = 0 :  pipeline ->          slow_mem(dmem)   (baseline)
//
// MEM_LATENCY = 1 with USE_CACHE = 0 is the old "ideal memory"
// (no stalls at all), so it is the reference for CPI comparisons.
//
// mem_stall = 1 while the request in MEM is not finished yet. The
// pipeline must freeze (see core_top) until it drops.
// ============================================================
module mem_stage import rv32i_pkg::*; #(
    parameter int USE_CACHE   = 1,
    parameter int MEM_LATENCY = 8,
    parameter int MEM_BURST   = 1
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        valid,        // instruction in MEM is real and not trapping
    input  ctrl_t       ctrl,
    input  logic [31:0] alu_result,   // Byte address
    input  logic [31:0] store_data,
    output logic [31:0] mem_rdata,
    output logic        mem_stall,

    // Cache statistics (all 0 when USE_CACHE = 0)
    output logic [31:0] ld_hit_cnt,
    output logic [31:0] ld_miss_cnt,
    output logic [31:0] st_hit_cnt,
    output logic [31:0] st_miss_cnt
);

  logic req_valid;
  assign req_valid = valid && (ctrl.mem_read || ctrl.mem_write);

  generate
    if (USE_CACHE != 0) begin : g_cache
      logic        m_valid, m_we, m_ready;
      logic [31:0] m_addr, m_wdata, m_rdata;
      logic [1:0]  m_size;
      logic        c_ready;

      cache #(.NUM_SETS(16), .BLOCK_SIZE(16), .ASSOC(1)) cache_inst (
          .clk           (clk),
          .rst_n         (rst_n),
          .req_valid     (req_valid),
          .req_we        (ctrl.mem_write),
          .req_addr      (alu_result),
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

      assign mem_stall = req_valid && !c_ready;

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
          .req_valid   (req_valid),
          .req_we      (ctrl.mem_write),
          .req_addr    (alu_result),
          .req_wdata   (store_data),
          .req_size    (ctrl.mem_size),
          .req_unsigned(ctrl.mem_unsigned),
          .resp_rdata  (mem_rdata),
          .resp_ready  (s_ready)
      );

      assign mem_stall  = req_valid && !s_ready;
      assign ld_hit_cnt  = 32'd0;
      assign ld_miss_cnt = 32'd0;
      assign st_hit_cnt  = 32'd0;
      assign st_miss_cnt = 32'd0;
    end
  endgenerate

endmodule : mem_stage
