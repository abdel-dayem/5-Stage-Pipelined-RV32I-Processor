// ============================================================
// tlb.sv — PHASE 3: Fully-Associative TLB + Hardware Page Walker
// ------------------------------------------------------------
// Organisation : Fully associative, ENTRIES entries (4..8),
//                FIFO replacement (invalid entries filled first).
// Page size    : 2^PAGE_BITS bytes (default 10 => 1 KB pages for
//                the 16 KB full-system dmem; unit test also checks
//                PAGE_BITS = 12 => 4 KB pages).
// Page table   : Small single-level array inside this module
//                (PT_ENTRIES entries), reset to identity mappings
//                for VPNs 0..PT_ENTRIES-1. Any VPN not present in
//                the array also resolves to identity (PPN = VPN).
//                A write port (pt_we/pt_wvpn/pt_wppn/pt_wperm) lets
//                unit tests install non-identity mappings (e.g.
//                VPN 0x123 -> PPN 0x007).
//
// Permission bits (entry perm[2:0] = {R, W, X}):
//   - perm[2] (R): read permitted
//   - perm[1] (W): write permitted
//   - perm[0] (X): execute permitted (reserved for I-side use)
//   - Default/reset mapping permission is 3'b111 (RWX allowed).
//   - The RV32I core has no page-fault exception path, so the TLB
//     stores and outputs perm via resp_perm/perm_ok without raising
//     a CPU trap.
//
// Timing & handshake:
//   - Hit in S_IDLE : combinational! tlb_hit = 1, tlb_ready = 1,
//                     and paddr is valid in the SAME cycle (0 stall).
//   - Miss in S_IDLE: tlb_ready = 0 (blocks cache/slow_mem and stalls
//                     pipeline). Hardware walker runs for WALK_LATENCY
//                     total stall cycles (including the miss-detect
//                     cycle), refills the TLB entry, and transitions
//                     back to S_IDLE where the replayed request hits.
//   - Counting      : downstream_ready indicates when the cache/mem
//                     finishes the translated request. Each load/store
//                     is counted EXACTLY ONCE as either a TLB hit or
//                     a TLB miss, even if the cache stalls after a hit
//                     or after a TLB refill replay.
// ============================================================
module tlb #(
    parameter int ENTRIES      = 4,   // 4..8 recommended
    parameter int PAGE_BITS    = 10,  // 10 => 1 KB pages, 12 => 4 KB pages
    parameter int WALK_LATENCY = 4,   // total stall cycles per TLB miss (>= 1)
    parameter int PT_ENTRIES   = 32   // internal single-level page table size
) (
    input  logic        clk,
    input  logic        rst_n,

    // Translation request interface
    input  logic        req_valid,
    input  logic        req_we,
    input  logic [31:0] vaddr,
    input  logic        downstream_ready, // cache/mem ready for this request (1'b1 if none)

    // Translation response
    output logic        tlb_hit,
    output logic        tlb_ready,
    output logic [31:0] paddr,
    output logic [2:0]  resp_perm,        // {R, W, X} from matching entry
    output logic        perm_ok,          // informational: 1 if access matches R/W bit

    // Optional page table write port (for unit tests; tie pt_we = 0 in core)
    input  logic                   pt_we,
    input  logic [31-PAGE_BITS:0]  pt_wvpn,
    input  logic [31-PAGE_BITS:0]  pt_wppn,
    input  logic [2:0]             pt_wperm,

    // Statistics (each load/store counted exactly once)
    output logic [31:0] hit_cnt,
    output logic [31:0] miss_cnt
);

  localparam int VPN_W      = 32 - PAGE_BITS;
  localparam int PTR_W      = (ENTRIES > 1) ? $clog2(ENTRIES) : 1;
  localparam int PT_PTR_W   = (PT_ENTRIES > 1) ? $clog2(PT_ENTRIES) : 1;
  localparam int WALK_CNT_W = (WALK_LATENCY > 2) ? $clog2(WALK_LATENCY) : 1;
  localparam logic [WALK_CNT_W-1:0] WALK_DONE =
      (WALK_LATENCY >= 2) ? WALK_CNT_W'(WALK_LATENCY - 2) : '0;

  // ---------------- TLB storage ----------------
  logic             valid_arr [ENTRIES];
  logic [VPN_W-1:0] vpn_arr   [ENTRIES];
  logic [VPN_W-1:0] ppn_arr   [ENTRIES];
  logic [2:0]       perm_arr  [ENTRIES];
  logic [PTR_W-1:0] fifo_ptr_q;

  // ---------------- Internal single-level page table ----------------
  // Reset to identity mappings for VPNs 0..PT_ENTRIES-1; any VPN not
  // found in the table falls back to identity (PPN = VPN, perm = RWX).
  logic                pt_valid_arr [PT_ENTRIES];
  logic [VPN_W-1:0]    pt_vpn_arr   [PT_ENTRIES];
  logic [VPN_W-1:0]    pt_ppn_arr   [PT_ENTRIES];
  logic [2:0]          pt_perm_arr  [PT_ENTRIES];
  logic [PT_PTR_W-1:0] pt_alloc_ptr_q;

  // ---------------- Address split ----------------
  logic [VPN_W-1:0]     req_vpn;
  logic [PAGE_BITS-1:0] req_off;

  assign req_vpn = vaddr[31:PAGE_BITS];
  assign req_off = vaddr[PAGE_BITS-1:0];

  // ---------------- FSM ----------------
  typedef enum logic {S_IDLE, S_WALK} state_e;
  state_e                  state_q;
  logic [VPN_W-1:0]        walk_vpn_q;
  logic [WALK_CNT_W-1:0]   walk_cnt_q;
  logic                    replay_q;   // 1 for the cycle right after refill
  logic                    counted_q;  // 1 if active MEM request was already counted

  // ---------------- Combinational TLB lookup ----------------
  logic             hit_match;
  logic [PTR_W-1:0] hit_idx;

  always_comb begin
    hit_match = 1'b0;
    hit_idx   = '0;
    for (int i = 0; i < ENTRIES; i++) begin
      if (!hit_match && valid_arr[i] && (vpn_arr[i] == req_vpn)) begin
        hit_match = 1'b1;
        hit_idx   = PTR_W'(i);
      end
    end
  end

  // Combinational outputs: zero-stall hit in S_IDLE
  assign tlb_hit   = (state_q == S_IDLE) && req_valid && hit_match;
  assign tlb_ready = tlb_hit;
  assign paddr     = tlb_hit ? {ppn_arr[hit_idx], req_off} : vaddr;
  assign resp_perm = tlb_hit ? perm_arr[hit_idx] : 3'b111;
  assign perm_ok   = !tlb_hit ? 1'b1 : (req_we ? resp_perm[1] : resp_perm[2]);

  // ---------------- Replacement victim selection ----------------
  // Fill invalid entries first (lowest index); once full, evict fifo_ptr_q.
  logic             has_invalid;
  logic [PTR_W-1:0] first_invalid;
  logic [PTR_W-1:0] victim_idx;

  always_comb begin
    has_invalid   = 1'b0;
    first_invalid = '0;
    for (int i = 0; i < ENTRIES; i++) begin
      if (!has_invalid && !valid_arr[i]) begin
        has_invalid   = 1'b1;
        first_invalid = PTR_W'(i);
      end
    end
    victim_idx = has_invalid ? first_invalid : fifo_ptr_q;
  end

  // ---------------- Page table lookup for walker ----------------
  logic [VPN_W-1:0] target_walk_vpn;
  logic             pt_found;
  logic [VPN_W-1:0] pt_lookup_ppn;
  logic [2:0]       pt_lookup_perm;

  assign target_walk_vpn = (state_q == S_WALK) ? walk_vpn_q : req_vpn;

  always_comb begin
    pt_found       = 1'b0;
    pt_lookup_ppn  = target_walk_vpn; // default identity mapping
    pt_lookup_perm = 3'b111;          // RWX
    for (int i = 0; i < PT_ENTRIES; i++) begin
      if (!pt_found && pt_valid_arr[i] && (pt_vpn_arr[i] == target_walk_vpn)) begin
        pt_found       = 1'b1;
        pt_lookup_ppn  = pt_ppn_arr[i];
        pt_lookup_perm = pt_perm_arr[i];
      end
    end
  end

  // ---------------- Page table write helper ----------------
  logic                pt_we_match;
  logic [PT_PTR_W-1:0] pt_we_idx;
  logic                pt_has_invalid;
  logic [PT_PTR_W-1:0] pt_first_invalid;

  always_comb begin
    pt_we_match      = 1'b0;
    pt_we_idx        = '0;
    pt_has_invalid   = 1'b0;
    pt_first_invalid = '0;
    for (int i = 0; i < PT_ENTRIES; i++) begin
      if (!pt_we_match && pt_valid_arr[i] && (pt_vpn_arr[i] == pt_wvpn)) begin
        pt_we_match = 1'b1;
        pt_we_idx   = PT_PTR_W'(i);
      end
      if (!pt_has_invalid && !pt_valid_arr[i]) begin
        pt_has_invalid   = 1'b1;
        pt_first_invalid = PT_PTR_W'(i);
      end
    end
  end

  // ---------------- Sequential logic ----------------
  logic req_complete;
  assign req_complete = req_valid && tlb_ready && downstream_ready;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q        <= S_IDLE;
      walk_vpn_q     <= '0;
      walk_cnt_q     <= '0;
      replay_q       <= 1'b0;
      counted_q      <= 1'b0;
      fifo_ptr_q     <= '0;
      pt_alloc_ptr_q <= '0;
      hit_cnt        <= 32'd0;
      miss_cnt       <= 32'd0;
      for (int i = 0; i < ENTRIES; i++) begin
        valid_arr[i] <= 1'b0;
        vpn_arr[i]   <= '0;
        ppn_arr[i]   <= '0;
        perm_arr[i]  <= 3'b111;
      end
      for (int i = 0; i < PT_ENTRIES; i++) begin
        pt_valid_arr[i] <= 1'b1;
        pt_vpn_arr[i]   <= VPN_W'(i);
        pt_ppn_arr[i]   <= VPN_W'(i);
        pt_perm_arr[i]  <= 3'b111;
      end
    end else begin
      // Page table update port (used by unit test to install non-identity mappings)
      if (pt_we) begin
        if (pt_we_match) begin
          pt_ppn_arr[pt_we_idx]  <= pt_wppn;
          pt_perm_arr[pt_we_idx] <= pt_wperm;
        end else if (pt_has_invalid) begin
          pt_valid_arr[pt_first_invalid] <= 1'b1;
          pt_vpn_arr[pt_first_invalid]   <= pt_wvpn;
          pt_ppn_arr[pt_first_invalid]   <= pt_wppn;
          pt_perm_arr[pt_first_invalid]  <= pt_wperm;
        end else begin
          pt_valid_arr[pt_alloc_ptr_q] <= 1'b1;
          pt_vpn_arr[pt_alloc_ptr_q]   <= pt_wvpn;
          pt_ppn_arr[pt_alloc_ptr_q]   <= pt_wppn;
          pt_perm_arr[pt_alloc_ptr_q]  <= pt_wperm;
          pt_alloc_ptr_q <= (pt_alloc_ptr_q == PT_PTR_W'(PT_ENTRIES - 1))
                            ? '0 : (pt_alloc_ptr_q + PT_PTR_W'(1));
        end
      end

      unique case (state_q)
        S_IDLE: begin
          if (!req_valid) begin
            replay_q  <= 1'b0;
            counted_q <= 1'b0;
          end else if (hit_match) begin
            // Count hit only once per request (not on replay, not while cache stalls)
            if (!replay_q && !counted_q) begin
              hit_cnt <= hit_cnt + 32'd1;
            end
            if (downstream_ready) begin
              replay_q  <= 1'b0;
              counted_q <= 1'b0;
            end else begin
              replay_q  <= 1'b0;
              counted_q <= 1'b1;
            end
          end else begin
            // TLB miss: count once, start hardware page table walk
            miss_cnt   <= miss_cnt + 32'd1;
            counted_q  <= 1'b1;
            replay_q   <= 1'b0;
            walk_vpn_q <= req_vpn;
            if (WALK_LATENCY <= 1) begin
              // Single-cycle walk: refill immediately and replay next cycle
              valid_arr[victim_idx] <= 1'b1;
              vpn_arr[victim_idx]   <= req_vpn;
              ppn_arr[victim_idx]   <= pt_lookup_ppn;
              perm_arr[victim_idx]  <= pt_lookup_perm;
              if (!has_invalid) begin
                fifo_ptr_q <= (fifo_ptr_q == PTR_W'(ENTRIES - 1))
                              ? '0 : (fifo_ptr_q + PTR_W'(1));
              end
              state_q    <= S_IDLE;
              walk_cnt_q <= '0;
              replay_q   <= 1'b1;
            end else begin
              state_q    <= S_WALK;
              walk_cnt_q <= '0;
            end
          end
        end

        S_WALK: begin
          if (walk_cnt_q == WALK_DONE) begin
            // Walk complete: refill TLB entry and replay next cycle
            valid_arr[victim_idx] <= 1'b1;
            vpn_arr[victim_idx]   <= walk_vpn_q;
            ppn_arr[victim_idx]   <= pt_lookup_ppn;
            perm_arr[victim_idx]  <= pt_lookup_perm;
            if (!has_invalid) begin
              fifo_ptr_q <= (fifo_ptr_q == PTR_W'(ENTRIES - 1))
                            ? '0 : (fifo_ptr_q + PTR_W'(1));
            end
            state_q    <= S_IDLE;
            walk_cnt_q <= '0;
            replay_q   <= 1'b1;
          end else begin
            walk_cnt_q <= walk_cnt_q + WALK_CNT_W'(1);
          end
        end

        default: state_q <= S_IDLE;
      endcase
    end
  end

  // ============================================================
  // BONUS (Person 6): TLB Assertions (A12-A15) & Functional Coverage
  // ============================================================
`ifndef SYNTHESIS
  logic                tlb_cov_en_q;
  logic                cur_was_miss_q;
  logic                prev_done_hit_q;
  logic                prev_done_miss_q;
  logic [ENTRIES-1:0]  all_valid_vec;

  always_comb begin
    for (int i = 0; i < ENTRIES; i++) begin
      all_valid_vec[i] = valid_arr[i];
    end
  end

  logic ev_hit, ev_miss, ev_miss_cold, ev_miss_evict;
  logic ev_walk_start, ev_walk_done, ev_refill, ev_replay_hit;

  assign ev_hit        = (state_q == S_IDLE) && req_valid && hit_match && !replay_q && !counted_q;
  assign ev_miss       = (state_q == S_IDLE) && req_valid && !hit_match;
  assign ev_miss_cold  = ev_miss && has_invalid;
  assign ev_miss_evict = ev_miss && !has_invalid;
  assign ev_walk_start = ev_miss;
  assign ev_walk_done  = ((state_q == S_WALK) && (walk_cnt_q == WALK_DONE)) ||
                         (ev_miss && (WALK_LATENCY <= 1));
  assign ev_refill     = ev_walk_done;
  assign ev_replay_hit = (state_q == S_IDLE) && req_valid && hit_match && replay_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      tlb_cov_en_q     <= 1'b0;
      cur_was_miss_q   <= 1'b0;
      prev_done_hit_q  <= 1'b0;
      prev_done_miss_q <= 1'b0;
    end else begin
      tlb_cov_en_q <= 1'b1;

      // Track whether the active request missed, and whether the immediately
      // preceding cycle completed a hit or a miss.
      if (req_complete) begin
        prev_done_hit_q  <= !cur_was_miss_q;
        prev_done_miss_q <=  cur_was_miss_q;
        cur_was_miss_q   <= 1'b0;
      end else begin
        prev_done_hit_q  <= 1'b0;
        prev_done_miss_q <= 1'b0;
        if (ev_miss)         cur_was_miss_q <= 1'b1;
        else if (!req_valid) cur_was_miss_q <= 1'b0;
      end

      // ------------------------- assertions -------------------------
      // A12: no two valid TLB entries share the same VPN
      for (int i = 0; i < ENTRIES; i++) begin
        for (int j = i + 1; j < ENTRIES; j++) begin
          assert (!(valid_arr[i] && valid_arr[j] && (vpn_arr[i] == vpn_arr[j])))
            else $error("[P6 ASSERT A12] duplicate valid VPN %0h in entries %0d and %0d",
                        vpn_arr[i], i, j);
        end
      end

      // A13: a TLB hit implies a valid matching entry at hit_idx
      if (tlb_hit) begin
        assert (valid_arr[hit_idx] && (vpn_arr[hit_idx] == req_vpn))
          else $error("[P6 ASSERT A13] tlb_hit without valid matching entry (idx=%0d vpn=%0h)",
                      hit_idx, req_vpn);
      end

      // A14: page offset of paddr always equals page offset of vaddr
      if (req_valid) begin
        assert (paddr[PAGE_BITS-1:0] == vaddr[PAGE_BITS-1:0])
          else $error("[P6 ASSERT A14] page offset mismatch: paddr=%08h vaddr=%08h",
                      paddr, vaddr);
      end

      // A15: walk counter never exceeds its bound
      assert (walk_cnt_q <= WALK_DONE)
        else $error("[P6 ASSERT A15] walk_cnt_q=%0d exceeded bound %0d",
                    walk_cnt_q, WALK_DONE);
    end
  end

  // ---------------- functional coverage (cover property) ----------------
  // Collected with `--coverage`; run `make tlb_cov`.
  cov_tlb_hit:              cover property (@(posedge clk) tlb_cov_en_q && ev_hit);
  cov_tlb_miss_cold:        cover property (@(posedge clk) tlb_cov_en_q && ev_miss_cold);
  cov_tlb_miss_evict:       cover property (@(posedge clk) tlb_cov_en_q && ev_miss_evict);
  cov_tlb_walk_start:       cover property (@(posedge clk) tlb_cov_en_q && ev_walk_start);
  cov_tlb_walk_done:        cover property (@(posedge clk) tlb_cov_en_q && ev_walk_done);
  cov_tlb_refill:           cover property (@(posedge clk) tlb_cov_en_q && ev_refill);
  cov_tlb_replay_hit:       cover property (@(posedge clk) tlb_cov_en_q && ev_replay_hit);
  cov_tlb_all_entries_used: cover property (@(posedge clk) tlb_cov_en_q && (&all_valid_vec));
  cov_tlb_load_hit:         cover property (@(posedge clk) tlb_cov_en_q && ev_hit && !req_we);
  cov_tlb_store_hit:        cover property (@(posedge clk) tlb_cov_en_q && ev_hit &&  req_we);
  cov_tlb_back_to_back_hit: cover property (@(posedge clk) tlb_cov_en_q && ev_hit && prev_done_hit_q);
  cov_tlb_miss_after_miss:  cover property (@(posedge clk) tlb_cov_en_q && ev_miss && prev_done_miss_q);
`endif

endmodule : tlb
