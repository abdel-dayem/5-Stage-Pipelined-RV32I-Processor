// ============================================================
// cache.sv — PHASE 3: Direct-mapped data cache
// ------------------------------------------------------------
// Organisation : direct-mapped (ASSOC must be 1), NUM_SETS lines,
//                BLOCK_SIZE bytes per line (default 16 sets x 16 B = 256 B)
// Write policy : write-through + no-write-allocate
//                (memory is always up to date, so there are no dirty
//                 bits and no eviction write-back)
// Read hit     : answered in the SAME cycle (resp_ready = 1), so a hit
//                costs the pipeline nothing.
// Read miss    : resp_ready = 0 while the line is fetched word by word
//                (S_FILL). When the fill finishes the same request is
//                replayed and now hits.
// Store        : always goes to memory; resp_ready follows the memory.
//                On a store hit the cached copy is updated as well.
//
// Address split (defaults):  tag = addr[31:8] | index = addr[7:4]
//                            word = addr[3:2] | byte = addr[1:0]
//
// Handshake with the pipeline (see mem_stage):
//   req_* must be held stable until resp_ready == 1.
//   mem_stall = req_valid && !resp_ready.
//   The requester must advance in the cycle resp_ready == 1.
//   (The hit/miss counters rely on that: one count per request.)
//   Misaligned requests must be filtered out before the cache.
// ============================================================
module cache #(
    parameter int NUM_SETS   = 16,
    parameter int BLOCK_SIZE = 16, // bytes per cache line (>= 8)
    parameter int ASSOC      = 1   // only 1 (direct-mapped) is implemented
) (
    input  logic        clk,
    input  logic        rst_n,

    // CPU-side request interface
    input  logic        req_valid,
    input  logic        req_we,
    input  logic [31:0] req_addr,
    input  logic [31:0] req_wdata,
    input  logic [1:0]  req_size,      // 00 byte, 01 half, 10 word
    input  logic        req_unsigned,  // loads: zero-extend instead of sign-extend
    output logic [31:0] resp_rdata,
    output logic        resp_ready,

    // Backing-memory interface (see slow_mem.sv for the protocol)
    output logic        mem_req_valid,
    output logic        mem_req_we,
    output logic [31:0] mem_req_addr,
    output logic [31:0] mem_req_wdata,
    output logic [1:0]  mem_req_size,
    input  logic [31:0] mem_resp_rdata,
    input  logic        mem_resp_ready,

    // Statistics (for the report)
    output logic [31:0] load_hit_cnt,
    output logic [31:0] load_miss_cnt,
    output logic [31:0] store_hit_cnt,
    output logic [31:0] store_miss_cnt
);

  localparam int WORDS  = BLOCK_SIZE / 4;
  localparam int OFF_W  = $clog2(BLOCK_SIZE);
  localparam int IDX_W  = $clog2(NUM_SETS);
  localparam int WOFF_W = $clog2(WORDS);
  localparam int TAG_W  = 32 - IDX_W - OFF_W;

  localparam logic [WOFF_W-1:0] LAST_WORD = WOFF_W'(WORDS - 1);

  initial begin
    if (ASSOC != 1)
      $fatal(1, "cache: only ASSOC=1 (direct-mapped) is implemented");
    if (BLOCK_SIZE < 8)
      $fatal(1, "cache: BLOCK_SIZE must be >= 8");
  end

  // ---------------- storage ----------------
  logic [TAG_W-1:0] tag_arr   [NUM_SETS];
  logic             valid_arr [NUM_SETS];
  logic [31:0]      data_arr  [NUM_SETS][WORDS];

  // ---------------- address fields ----------------
  logic [TAG_W-1:0]  req_tag;
  logic [IDX_W-1:0]  req_idx;
  logic [WOFF_W-1:0] req_woff;
  logic [1:0]        req_boff;

  assign req_tag  = req_addr[31 : IDX_W + OFF_W];
  assign req_idx  = req_addr[IDX_W + OFF_W - 1 : OFF_W];
  assign req_woff = req_addr[OFF_W - 1 : 2];
  assign req_boff = req_addr[1:0];

  // ---------------- hit detection (combinational) ----------------
  logic        hit;
  logic [31:0] line_word;

  assign hit       = valid_arr[req_idx] && (tag_arr[req_idx] == req_tag);
  assign line_word = data_arr[req_idx][req_woff];

  // ---------------- sub-word helpers ----------------
  // Pick the requested byte/half/word out of a 32-bit word and extend it.
  function automatic logic [31:0] extract(input logic [31:0] w,
                                          input logic [1:0]  boff,
                                          input logic [1:0]  size,
                                          input logic        uns);
    logic [7:0]  b;
    logic [15:0] h;
    begin
      case (boff)
        2'd0:    b = w[7:0];
        2'd1:    b = w[15:8];
        2'd2:    b = w[23:16];
        default: b = w[31:24];
      endcase
      h = boff[1] ? w[31:16] : w[15:0];
      case (size)
        2'b00:   extract = uns ? {24'd0, b} : {{24{b[7]}}, b};
        2'b01:   extract = uns ? {16'd0, h} : {{16{h[15]}}, h};
        default: extract = w;
      endcase
    end
  endfunction

  // Write a byte/half/word into the right lanes of an existing word.
  function automatic logic [31:0] merge(input logic [31:0] old,
                                        input logic [31:0] wd,
                                        input logic [1:0]  boff,
                                        input logic [1:0]  size);
    logic [31:0] r;
    begin
      r = old;
      case (size)
        2'b00: begin
          case (boff)
            2'd0:    r[7:0]   = wd[7:0];
            2'd1:    r[15:8]  = wd[7:0];
            2'd2:    r[23:16] = wd[7:0];
            default: r[31:24] = wd[7:0];
          endcase
        end
        2'b01: begin
          if (boff[1]) r[31:16] = wd[15:0];
          else         r[15:0]  = wd[15:0];
        end
        default: r = wd;
      endcase
      merge = r;
    end
  endfunction

  // ---------------- FSM ----------------
  typedef enum logic {S_IDLE, S_FILL} state_e;
  state_e            state_q;
  logic [IDX_W-1:0]  fill_idx_q;
  logic [TAG_W-1:0]  fill_tag_q;
  logic [WOFF_W-1:0] fill_word_q;
  logic              fill_done_q;  // 1 for exactly the replay cycle after a fill

  // ---------------- combinational outputs ----------------
  always_comb begin
    resp_rdata    = extract(line_word, req_boff, req_size, req_unsigned);
    resp_ready    = 1'b1;

    mem_req_valid = 1'b0;
    mem_req_we    = 1'b0;
    mem_req_addr  = req_addr;
    mem_req_wdata = req_wdata;
    mem_req_size  = req_size;

    if (state_q == S_FILL) begin
      // Fetch the missing line, one word per request.
      mem_req_valid = 1'b1;
      mem_req_we    = 1'b0;
      mem_req_addr  = {fill_tag_q, fill_idx_q, fill_word_q, 2'b00};
      mem_req_size  = 2'b10;
      resp_ready    = 1'b0;
    end else if (req_valid) begin
      if (req_we) begin
        // Write-through: the store completes when memory completes.
        mem_req_valid = 1'b1;
        mem_req_we    = 1'b1;
        resp_ready    = mem_resp_ready;
      end else begin
        resp_ready    = hit;       // hit -> answer now, miss -> stall
      end
    end
  end

  // ---------------- sequential logic ----------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q        <= S_IDLE;
      fill_idx_q     <= '0;
      fill_tag_q     <= '0;
      fill_word_q    <= '0;
      fill_done_q    <= 1'b0;
      load_hit_cnt   <= 32'd0;
      load_miss_cnt  <= 32'd0;
      store_hit_cnt  <= 32'd0;
      store_miss_cnt <= 32'd0;
      for (int i = 0; i < NUM_SETS; i++) begin
        valid_arr[i] <= 1'b0;
      end
    end else begin
      fill_done_q <= 1'b0;

      unique case (state_q)
        S_IDLE: begin
          if (req_valid && !req_we) begin
            if (hit) begin
              // The replay after a fill is not a new access: do not count it.
              if (!fill_done_q) load_hit_cnt <= load_hit_cnt + 32'd1;
            end else begin
              load_miss_cnt <= load_miss_cnt + 32'd1;
              state_q       <= S_FILL;
              fill_idx_q    <= req_idx;
              fill_tag_q    <= req_tag;
              fill_word_q   <= '0;
              valid_arr[req_idx] <= 1'b0; // a half-filled line must never hit
            end
          end else if (req_valid && req_we && mem_resp_ready) begin
            // Store completed in memory this cycle.
            if (hit) begin
              data_arr[req_idx][req_woff] <=
                  merge(line_word, req_wdata, req_boff, req_size);
              store_hit_cnt <= store_hit_cnt + 32'd1;
            end else begin
              store_miss_cnt <= store_miss_cnt + 32'd1; // no-write-allocate
            end
          end
        end

        S_FILL: begin
          if (mem_resp_ready) begin
            data_arr[fill_idx_q][fill_word_q] <= mem_resp_rdata;
            if (fill_word_q == LAST_WORD) begin
              tag_arr[fill_idx_q]   <= fill_tag_q;
              valid_arr[fill_idx_q] <= 1'b1;
              state_q               <= S_IDLE;
              fill_done_q           <= 1'b1;
            end else begin
              fill_word_q <= fill_word_q + WOFF_W'(1);
            end
          end
        end

        default: state_q <= S_IDLE;
      endcase
    end
  end

  // ============================================================
  // BONUS (Person 5): assertions + functional coverage for the cache
  // ============================================================
`ifndef SYNTHESIS
  // ---------- bookkeeping used only by the checks below ----------
  logic [31:0]         done_cnt_q;        // requests completed so far
  logic                blocked_q;         // last cycle: request present but not ready
  logic                prev_we_q, prev_unsigned_q;
  logic [31:0]         prev_addr_q, prev_wdata_q;
  logic [1:0]          prev_size_q;
  logic [31:0]         fill_cycles_q;     // cycles spent in the current fill
  logic [NUM_SETS-1:0] sets_touched_q;    // which sets were accessed at least once
  logic                was_replay_q;      // last cycle was the replay of a miss
  logic                last_cmiss_ok_q;   // the previous conflict miss ...
  logic [IDX_W-1:0]    last_cmiss_idx_q;  // ... was on this set
  logic                st_miss_ok_q;      // a store missed (no-write-allocate) on this line
  logic [TAG_W-1:0]    st_miss_tag_q;
  logic [IDX_W-1:0]    st_miss_idx_q;

  // coverage is only sampled once reset is over
  logic cov_en_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) cov_en_q <= 1'b0;
    else        cov_en_q <= 1'b1;
  end

  // one-cycle "events" (pre-edge values: what happens at the coming clock edge)
  logic ev_load, ev_load_hit, ev_load_miss, ev_cold_miss, ev_conflict_miss, ev_replay_hit;
  logic ev_store_done, ev_store_hit, ev_store_miss, ev_fill_done;

  assign ev_load          = (state_q == S_IDLE) && req_valid && !req_we;
  assign ev_load_hit      = ev_load && hit && !fill_done_q;
  assign ev_load_miss     = ev_load && !hit;
  assign ev_cold_miss     = ev_load_miss && !valid_arr[req_idx];
  assign ev_conflict_miss = ev_load_miss &&  valid_arr[req_idx];
  assign ev_replay_hit    = ev_load && hit && fill_done_q;
  assign ev_store_done    = (state_q == S_IDLE) && req_valid && req_we && mem_resp_ready;
  assign ev_store_hit     = ev_store_done &&  hit;
  assign ev_store_miss    = ev_store_done && !hit;
  assign ev_fill_done     = (state_q == S_FILL) && mem_resp_ready && (fill_word_q == LAST_WORD);

  logic [31:0] cnt_sum;
  assign cnt_sum = load_hit_cnt + load_miss_cnt + store_hit_cnt + store_miss_cnt;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      done_cnt_q       <= 32'd0;
      blocked_q        <= 1'b0;
      prev_we_q        <= 1'b0;
      prev_unsigned_q  <= 1'b0;
      prev_addr_q      <= 32'd0;
      prev_wdata_q     <= 32'd0;
      prev_size_q      <= 2'd0;
      fill_cycles_q    <= 32'd0;
      sets_touched_q   <= '0;
      was_replay_q     <= 1'b0;
      last_cmiss_ok_q  <= 1'b0;
      last_cmiss_idx_q <= '0;
      st_miss_ok_q     <= 1'b0;
      st_miss_tag_q    <= '0;
      st_miss_idx_q    <= '0;
    end else begin
      // ------------------------- assertions -------------------------
      // A1: while a line is being fetched the cache never answers.
      assert (!(state_q == S_FILL && resp_ready))
        else $error("[P5 ASSERT A1] resp_ready asserted during S_FILL");

      // A2: a half-filled line is never valid (it could hit with wrong data).
      assert (state_q != S_FILL || !valid_arr[fill_idx_q])
        else $error("[P5 ASSERT A2] line %0d is valid while it is still being filled", fill_idx_q);

      // A3: request stability. A request that was not answered must be presented
      //     unchanged in the next cycle (the pipeline must really be frozen).
      if (blocked_q) begin
        assert (req_valid && req_addr == prev_addr_q && req_we == prev_we_q &&
                req_size == prev_size_q && req_unsigned == prev_unsigned_q &&
                (!req_we || req_wdata == prev_wdata_q))
          else $error("[P5 ASSERT A3] request changed while it was still waiting (addr %08h -> %08h)",
                      prev_addr_q, req_addr);
      end

      // A4: memory traffic is only what the policy allows:
      //     reads only while filling, writes only for stores (write-through).
      assert (!(mem_req_valid && !mem_req_we) || state_q == S_FILL)
        else $error("[P5 ASSERT A4] memory READ outside of a line fill");
      assert (!(mem_req_valid && mem_req_we) || (state_q == S_IDLE && req_valid && req_we))
        else $error("[P5 ASSERT A4] memory WRITE that is not a CPU store");

      // A5: every request is counted exactly once. (A miss is counted one request
      //     ahead: from the miss until its replay completes, counters = completed + 1.)
      assert (cnt_sum == done_cnt_q + ((state_q == S_FILL || fill_done_q) ? 32'd1 : 32'd0))
        else $error("[P5 ASSERT A5] counters (%0d) disagree with completed requests (%0d)", cnt_sum, done_cnt_q);

      // A6: bounded latency. A line fill must finish (no deadlock in the FSM).
      assert (fill_cycles_q < 32'd10000)
        else $error("[P5 ASSERT A6] line fill did not finish within 10000 cycles");

      // ----------------------- bookkeeping -----------------------
      if (req_valid && resp_ready) done_cnt_q <= done_cnt_q + 32'd1;
      blocked_q       <= req_valid && !resp_ready;
      prev_we_q       <= req_we;
      prev_unsigned_q <= req_unsigned;
      prev_addr_q     <= req_addr;
      prev_wdata_q    <= req_wdata;
      prev_size_q     <= req_size;
      fill_cycles_q   <= (state_q == S_FILL) ? fill_cycles_q + 32'd1 : 32'd0;
      if (req_valid) sets_touched_q[req_idx] <= 1'b1;
      was_replay_q    <= ev_replay_hit;

      if (ev_conflict_miss) begin
        last_cmiss_ok_q  <= 1'b1;
        last_cmiss_idx_q <= req_idx;
      end
      if (ev_store_miss) begin
        st_miss_ok_q  <= 1'b1;
        st_miss_tag_q <= req_tag;
        st_miss_idx_q <= req_idx;
      end
    end
  end

  // ---------------- functional coverage (cover property) ----------------
  // Collected with `--coverage --coverage-user`; see `make cache_cov`.
  cov_load_hit:        cover property (@(posedge clk) cov_en_q && ev_load_hit);
  cov_load_miss_cold:  cover property (@(posedge clk) cov_en_q && ev_cold_miss);
  cov_load_miss_evict: cover property (@(posedge clk) cov_en_q && ev_conflict_miss);
  cov_replay_hit:      cover property (@(posedge clk) cov_en_q && ev_replay_hit);
  cov_fill_complete:   cover property (@(posedge clk) cov_en_q && ev_fill_done);
  cov_store_hit:       cover property (@(posedge clk) cov_en_q && ev_store_hit);
  cov_store_miss:      cover property (@(posedge clk) cov_en_q && ev_store_miss);

  cov_store_hit_sb:    cover property (@(posedge clk) cov_en_q && ev_store_hit && req_size == 2'b00);
  cov_store_hit_sh:    cover property (@(posedge clk) cov_en_q && ev_store_hit && req_size == 2'b01);
  cov_store_hit_sw:    cover property (@(posedge clk) cov_en_q && ev_store_hit && req_size == 2'b10);

  cov_load_lb:         cover property (@(posedge clk) cov_en_q && ev_load_hit && req_size == 2'b00 && !req_unsigned);
  cov_load_lbu:        cover property (@(posedge clk) cov_en_q && ev_load_hit && req_size == 2'b00 &&  req_unsigned);
  cov_load_lh:         cover property (@(posedge clk) cov_en_q && ev_load_hit && req_size == 2'b01 && !req_unsigned);
  cov_load_lhu:        cover property (@(posedge clk) cov_en_q && ev_load_hit && req_size == 2'b01 &&  req_unsigned);
  cov_load_lw:         cover property (@(posedge clk) cov_en_q && ev_load_hit && req_size == 2'b10);

  cov_hit_word0:       cover property (@(posedge clk) cov_en_q && ev_load_hit && req_woff == WOFF_W'(0));
  cov_hit_word1:       cover property (@(posedge clk) cov_en_q && ev_load_hit && req_woff == WOFF_W'(1));
  cov_hit_word2:       cover property (@(posedge clk) cov_en_q && ev_load_hit && req_woff == WOFF_W'(2));
  cov_hit_word3:       cover property (@(posedge clk) cov_en_q && ev_load_hit && req_woff == WOFF_W'(3));

  // two evictions in a row on the same set = conflict thrashing
  cov_thrash_same_set: cover property (@(posedge clk) cov_en_q &&
                         ev_conflict_miss && last_cmiss_ok_q && last_cmiss_idx_q == req_idx);
  // a miss right after the replay of the previous miss (back-to-back misses)
  cov_miss_after_miss: cover property (@(posedge clk) cov_en_q && ev_load_miss && was_replay_q);
  // no-write-allocate: a store missed, and the next load of that line misses too
  cov_no_write_alloc:  cover property (@(posedge clk) cov_en_q &&
                         ev_load_miss && st_miss_ok_q && st_miss_tag_q == req_tag && st_miss_idx_q == req_idx);
  // every one of the sets was used at least once
  cov_all_sets_used:   cover property (@(posedge clk) cov_en_q && &sets_touched_q);
`endif

endmodule : cache
