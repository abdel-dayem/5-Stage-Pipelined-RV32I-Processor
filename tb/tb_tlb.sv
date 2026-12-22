// ============================================================
// tb_tlb.sv — Stand-alone self-checking unit testbench for tlb.sv
// Run with:  make tlb_unit
//
// Instantiates three TLB configurations:
//   - u_p10 : ENTRIES=4, PAGE_BITS=10 (1 KB pages), WALK_LATENCY=4
//   - u_p12 : ENTRIES=4, PAGE_BITS=12 (4 KB pages), WALK_LATENCY=4
//   - u_e8  : ENTRIES=8, PAGE_BITS=10 (1 KB pages), WALK_LATENCY=4
//
// Verifies:
//   1. Reset state (all invalid, counters zero)
//   2. Cold miss and exact WALK_LATENCY stall cycles
//   3. Same-cycle combinational hit (0 stall cycles)
//   4. Non-identity translation (e.g., VPN 0x123 -> PPN 0x007)
//   5. Page offset preserved verbatim across hit and refill
//   6. FIFO eviction order (invalid filled first; hitting oldest
//      entry does NOT refresh its FIFO position)
//   7. Back-to-back hits and back-to-back misses
//   8. Downstream backpressure (hit/miss counted once even when
//      downstream_ready is held low for multiple cycles)
//   9. Permission bit propagation (R/W/X stored and exposed)
//  10. Both PAGE_BITS=10 and PAGE_BITS=12, plus ENTRIES=8
// ============================================================
`timescale 1ns/1ps

module tb_tlb;

  logic clk   = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk <= ~clk;

  int errors = 0;

  // ---------------- Instance 1: 4 entries, 1 KB pages ----------------
  logic        p10_req_valid = 1'b0;
  logic        p10_req_we    = 1'b0;
  logic [31:0] p10_vaddr     = '0;
  logic        p10_ds_ready  = 1'b1;
  logic        p10_hit, p10_ready, p10_perm_ok;
  logic [31:0] p10_paddr, p10_hit_cnt, p10_miss_cnt;
  logic [2:0]  p10_perm;
  logic        p10_pt_we    = 1'b0;
  logic [21:0] p10_pt_wvpn  = '0;
  logic [21:0] p10_pt_wppn  = '0;
  logic [2:0]  p10_pt_wperm = 3'b111;

  tlb #(.ENTRIES(4), .PAGE_BITS(10), .WALK_LATENCY(4)) u_p10 (
      .clk(clk), .rst_n(rst_n),
      .req_valid(p10_req_valid), .req_we(p10_req_we),
      .vaddr(p10_vaddr), .downstream_ready(p10_ds_ready),
      .tlb_hit(p10_hit), .tlb_ready(p10_ready),
      .paddr(p10_paddr), .resp_perm(p10_perm), .perm_ok(p10_perm_ok),
      .pt_we(p10_pt_we), .pt_wvpn(p10_pt_wvpn),
      .pt_wppn(p10_pt_wppn), .pt_wperm(p10_pt_wperm),
      .hit_cnt(p10_hit_cnt), .miss_cnt(p10_miss_cnt)
  );

  // ---------------- Instance 2: 4 entries, 4 KB pages ----------------
  logic        p12_req_valid = 1'b0;
  logic        p12_req_we    = 1'b0;
  logic [31:0] p12_vaddr     = '0;
  logic        p12_ds_ready  = 1'b1;
  logic        p12_hit, p12_ready, p12_perm_ok;
  logic [31:0] p12_paddr, p12_hit_cnt, p12_miss_cnt;
  logic [2:0]  p12_perm;
  logic        p12_pt_we    = 1'b0;
  logic [19:0] p12_pt_wvpn  = '0;
  logic [19:0] p12_pt_wppn  = '0;
  logic [2:0]  p12_pt_wperm = 3'b111;

  tlb #(.ENTRIES(4), .PAGE_BITS(12), .WALK_LATENCY(4)) u_p12 (
      .clk(clk), .rst_n(rst_n),
      .req_valid(p12_req_valid), .req_we(p12_req_we),
      .vaddr(p12_vaddr), .downstream_ready(p12_ds_ready),
      .tlb_hit(p12_hit), .tlb_ready(p12_ready),
      .paddr(p12_paddr), .resp_perm(p12_perm), .perm_ok(p12_perm_ok),
      .pt_we(p12_pt_we), .pt_wvpn(p12_pt_wvpn),
      .pt_wppn(p12_pt_wppn), .pt_wperm(p12_pt_wperm),
      .hit_cnt(p12_hit_cnt), .miss_cnt(p12_miss_cnt)
  );

  // ---------------- Instance 3: 8 entries, 1 KB pages ----------------
  logic        e8_req_valid = 1'b0;
  logic        e8_req_we    = 1'b0;
  logic [31:0] e8_vaddr     = '0;
  logic        e8_ds_ready  = 1'b1;
  logic        e8_hit, e8_ready, e8_perm_ok;
  logic [31:0] e8_paddr, e8_hit_cnt, e8_miss_cnt;
  logic [2:0]  e8_perm;

  tlb #(.ENTRIES(8), .PAGE_BITS(10), .WALK_LATENCY(4)) u_e8 (
      .clk(clk), .rst_n(rst_n),
      .req_valid(e8_req_valid), .req_we(e8_req_we),
      .vaddr(e8_vaddr), .downstream_ready(e8_ds_ready),
      .tlb_hit(e8_hit), .tlb_ready(e8_ready),
      .paddr(e8_paddr), .resp_perm(e8_perm), .perm_ok(e8_perm_ok),
      .pt_we(1'b0), .pt_wvpn('0), .pt_wppn('0), .pt_wperm(3'b111),
      .hit_cnt(e8_hit_cnt), .miss_cnt(e8_miss_cnt)
  );

  // ---------------- Helper tasks ----------------
  task automatic check_eq32(input string label, input logic [31:0] got, input logic [31:0] exp);
    if (got !== exp) begin
      $error("[tb_tlb] %s: got 0x%08h (%0d), expected 0x%08h (%0d)", label, got, got, exp, exp);
      errors++;
    end
  endtask

  task automatic check_eq1(input string label, input logic got, input logic exp);
    if (got !== exp) begin
      $error("[tb_tlb] %s: got %0b, expected %0b", label, got, exp);
      errors++;
    end
  endtask

  // Perform one request on u_p10; returns number of cycles tlb_ready was 0
  task automatic p10_access(
      input  string       name,
      input  logic        we,
      input  logic [31:0] va,
      input  logic [31:0] exp_pa,
      input  int          exp_stalls,
      input  int          ds_wait_cycles = 0
  );
    int stalls;
    begin
      @(negedge clk);
      p10_req_valid = 1'b1;
      p10_req_we    = we;
      p10_vaddr     = va;
      p10_ds_ready  = (ds_wait_cycles == 0);
      stalls        = 0;
      #1;
      while (!p10_ready) begin
        stalls++;
        @(negedge clk);
        #1;
      end
      check_eq32({name, " paddr"}, p10_paddr, exp_pa);
      check_eq32({name, " stalls"}, 32'(stalls), 32'(exp_stalls));
      // Hold request if downstream backpressure requested
      for (int w = 0; w < ds_wait_cycles; w++) begin
        @(posedge clk);
        @(negedge clk);
        p10_ds_ready = (w == ds_wait_cycles - 1);
      end
      @(posedge clk);
      #1;
    end
  endtask

  task automatic p10_idle(input int n = 1);
    @(negedge clk);
    p10_req_valid = 1'b0;
    p10_ds_ready  = 1'b1;
    repeat (n) @(negedge clk);
  endtask

  task automatic p10_pt_install(input logic [21:0] vpn, input logic [21:0] ppn, input logic [2:0] perm);
    @(negedge clk);
    p10_pt_we    = 1'b1;
    p10_pt_wvpn  = vpn;
    p10_pt_wppn  = ppn;
    p10_pt_wperm = perm;
    @(posedge clk);
    @(negedge clk);
    p10_pt_we = 1'b0;
  endtask

  // Perform one request on u_p12
  task automatic p12_access(
      input  string       name,
      input  logic        we,
      input  logic [31:0] va,
      input  logic [31:0] exp_pa,
      input  int          exp_stalls
  );
    int stalls;
    begin
      @(negedge clk);
      p12_req_valid = 1'b1;
      p12_req_we    = we;
      p12_vaddr     = va;
      p12_ds_ready  = 1'b1;
      stalls        = 0;
      #1;
      while (!p12_ready) begin
        stalls++;
        @(negedge clk);
        #1;
      end
      check_eq32({name, " paddr"}, p12_paddr, exp_pa);
      check_eq32({name, " stalls"}, 32'(stalls), 32'(exp_stalls));
      @(posedge clk);
      #1;
    end
  endtask

  task automatic p12_idle(input int n = 1);
    @(negedge clk);
    p12_req_valid = 1'b0;
    repeat (n) @(negedge clk);
  endtask

  task automatic p12_pt_install(input logic [19:0] vpn, input logic [19:0] ppn, input logic [2:0] perm);
    @(negedge clk);
    p12_pt_we    = 1'b1;
    p12_pt_wvpn  = vpn;
    p12_pt_wppn  = ppn;
    p12_pt_wperm = perm;
    @(posedge clk);
    @(negedge clk);
    p12_pt_we = 1'b0;
  endtask

  // Perform one request on u_e8
  task automatic e8_access(
      input  string       name,
      input  logic [31:0] va,
      input  logic [31:0] exp_pa,
      input  int          exp_stalls
  );
    int stalls;
    begin
      @(negedge clk);
      e8_req_valid = 1'b1;
      e8_req_we    = 1'b0;
      e8_vaddr     = va;
      e8_ds_ready  = 1'b1;
      stalls       = 0;
      #1;
      while (!e8_ready) begin
        stalls++;
        @(negedge clk);
        #1;
      end
      check_eq32({name, " paddr"}, e8_paddr, exp_pa);
      check_eq32({name, " stalls"}, 32'(stalls), 32'(exp_stalls));
      @(posedge clk);
      #1;
    end
  endtask

  initial begin
    $dumpfile("tlb_dump.vcd");
    $dumpvars(0, tb_tlb);

    // 1. Reset check
    rst_n = 1'b0;
    repeat (3) @(posedge clk);
    #1;
    check_eq32("p10 reset hits",   p10_hit_cnt,  32'd0);
    check_eq32("p10 reset misses", p10_miss_cnt, 32'd0);
    check_eq32("p12 reset hits",   p12_hit_cnt,  32'd0);
    check_eq32("p12 reset misses", p12_miss_cnt, 32'd0);
    for (int i = 0; i < 4; i++) begin
      check_eq1("p10 reset valid", u_p10.valid_arr[i], 1'b0);
      check_eq1("p12 reset valid", u_p12.valid_arr[i], 1'b0);
    end
    rst_n = 1'b1;
    p10_idle(1);

    // ========================================================
    // PART A: PAGE_BITS = 10 (1 KB pages), ENTRIES = 4
    // ========================================================
    // 2. Cold miss on VPN 0 (page 0x0000_0000..0x0000_03FF) -> 4 stalls
    p10_access("p10 cold miss P0", 1'b0, 32'h0000_0124, 32'h0000_0124, 4);
    check_eq32("p10 cnt after P0 miss", p10_miss_cnt, 32'd1);
    check_eq32("p10 hit after P0 miss", p10_hit_cnt,  32'd0);

    // 3. Same-cycle hit on different offset in same page (spatial locality)
    p10_access("p10 hit P0+0x3FC", 1'b0, 32'h0000_03FC, 32'h0000_03FC, 0);
    // Back-to-back store hit on P0
    p10_access("p10 b2b store hit P0", 1'b1, 32'h0000_0008, 32'h0000_0008, 0);
    check_eq32("p10 hit cnt after 2 hits", p10_hit_cnt, 32'd2);

    // 4. Fill remaining 3 entries (P1, P2, P3) — back-to-back misses
    p10_access("p10 cold miss P1", 1'b0, 32'h0000_0400, 32'h0000_0400, 4);
    p10_access("p10 cold miss P2", 1'b0, 32'h0000_0810, 32'h0000_0810, 4);
    p10_access("p10 cold miss P3", 1'b0, 32'h0000_0C20, 32'h0000_0C20, 4);
    check_eq32("p10 misses after 4 pages", p10_miss_cnt, 32'd4);

    // 5. FIFO check: hit P0 first — under FIFO, P0 must STILL be oldest!
    p10_access("p10 hit P0 before evict", 1'b0, 32'h0000_0040, 32'h0000_0040, 0);
    // Now access P4 -> must evict P0 (slot 0), keeping P1, P2, P3
    p10_access("p10 miss P4 evicts P0", 1'b0, 32'h0000_1004, 32'h0000_1004, 4);
    p10_access("p10 P1 still hits",     1'b0, 32'h0000_0408, 32'h0000_0408, 0);
    p10_access("p10 P2 still hits",     1'b0, 32'h0000_080C, 32'h0000_080C, 0);
    p10_access("p10 P3 still hits",     1'b0, 32'h0000_0C00, 32'h0000_0C00, 0);
    // Accessing P0 must now MISS (proves P0 was evicted, not P1) and evict P1!
    p10_access("p10 P0 misses (evicted) & evicts P1", 1'b0, 32'h0000_0000, 32'h0000_0000, 4);
    // Accessing P1 must now MISS (proves FIFO moved to slot 1)
    p10_access("p10 P1 misses (evicted) & evicts P2", 1'b0, 32'h0000_0400, 32'h0000_0400, 4);
    check_eq32("p10 hits after FIFO check",   p10_hit_cnt,  32'd6);
    check_eq32("p10 misses after FIFO check", p10_miss_cnt, 32'd7);

    // 6. Downstream backpressure: hit with 5-cycle cache stall -> STILL 1 hit
    p10_access("p10 hit w/ ds wait", 1'b0, 32'h0000_0004, 32'h0000_0004, 0, 5);
    check_eq32("p10 hit cnt after ds wait", p10_hit_cnt, 32'd7);
    // Miss with 5-cycle cache stall -> STILL 1 miss, 0 extra hits
    p10_access("p10 miss w/ ds wait", 1'b0, 32'h0000_1408, 32'h0000_1408, 4, 5);
    check_eq32("p10 hit cnt after miss+ds wait",  p10_hit_cnt,  32'd7);
    check_eq32("p10 miss cnt after miss+ds wait", p10_miss_cnt, 32'd8);

    // 7. Non-identity mapping & permission bits on u_p10 (VPN 0x123 -> PPN 0x007, perm=R-only 3'b100)
    p10_pt_install(22'h000123, 22'h000007, 3'b100);
    // vaddr = (0x123 << 10) | 0x2A4 = 0x0004_8EA4 -> paddr = (0x007 << 10) | 0x2A4 = 0x0000_1EA4
    p10_access("p10 non-id miss 0x123->0x007", 1'b0, (32'h123 << 10) | 32'h2A4, (32'h007 << 10) | 32'h2A4, 4);
    check_eq32("p10 resp_perm R-only", {29'd0, p10_perm}, 32'd4);
    check_eq1("p10 read perm_ok", p10_perm_ok, 1'b1);
    // Hit with different offset on same non-identity page, write check shows perm_ok=0 (no trap)
    p10_access("p10 non-id hit offset 0x0F8", 1'b1, (32'h123 << 10) | 32'h0F8, (32'h007 << 10) | 32'h0F8, 0);
    check_eq1("p10 write perm_ok on R-only", p10_perm_ok, 1'b0);
    p10_idle(1);

    // ========================================================
    // PART B: PAGE_BITS = 12 (4 KB pages), ENTRIES = 4
    // ========================================================
    p12_pt_install(20'h00123, 20'h00007, 3'b110);
    // Cold miss on VPN 0x123 -> PPN 0x007 with offset 0xABC preserved
    p12_access("p12 non-id miss 0x123->0x007", 1'b0, 32'h0012_3ABC, 32'h0000_7ABC, 4);
    // Same-cycle hit with different offset 0x004
    p12_access("p12 non-id hit offset 0x004",  1'b0, 32'h0012_3004, 32'h0000_7004, 0);
    // Identity fallback for VPN 0x00002 (in table) and VPN 0x00555 (outside table)
    p12_access("p12 id miss VPN 2",     1'b0, 32'h0000_2550, 32'h0000_2550, 4);
    p12_access("p12 id miss VPN 0x555", 1'b0, 32'h0055_5FFC, 32'h0055_5FFC, 4);
    p12_access("p12 id miss VPN 3",     1'b0, 32'h0000_3100, 32'h0000_3100, 4);
    // 5th distinct VPN evicts 0x123 (FIFO slot 0)
    p12_access("p12 evict 0x123",       1'b0, 32'h0000_4200, 32'h0000_4200, 4);
    p12_access("p12 0x123 misses again",1'b0, 32'h0012_3111, 32'h0000_7111, 4);
    check_eq32("p12 hits",   p12_hit_cnt,  32'd1);
    check_eq32("p12 misses", p12_miss_cnt, 32'd6);
    p12_idle(1);

    // ========================================================
    // PART C: ENTRIES = 8, PAGE_BITS = 10 (verify parameter range 4..8)
    // ========================================================
    for (int p = 0; p < 8; p++) begin
      e8_access($sformatf("e8 cold miss P%0d", p), 32'(p) << 10, 32'(p) << 10, 4);
    end
    // All 8 pages must hit (no eviction occurred)
    for (int p = 0; p < 8; p++) begin
      e8_access($sformatf("e8 hit P%0d", p), (32'(p) << 10) | 32'h14, (32'(p) << 10) | 32'h14, 0);
    end
    // 9th page evicts P0
    e8_access("e8 miss P8 evicts P0", 32'd8 << 10, 32'd8 << 10, 4);
    e8_access("e8 P0 misses",         32'd0,       32'd0,       4);
    check_eq32("e8 hits",   e8_hit_cnt,  32'd8);
    check_eq32("e8 misses", e8_miss_cnt, 32'd10);

    $display("tb_tlb: p10 hits=%0d misses=%0d | p12 hits=%0d misses=%0d | e8 hits=%0d misses=%0d",
             p10_hit_cnt, p10_miss_cnt, p12_hit_cnt, p12_miss_cnt, e8_hit_cnt, e8_miss_cnt);
    if (errors == 0) begin
      $display("tb_tlb: PASS (0 errors)");
      $finish;
    end else begin
      $fatal(1, "tb_tlb: FAIL (%0d errors)", errors);
    end
  end

  initial begin
    #100_000;
    $fatal(1, "tb_tlb: TIMEOUT");
  end

endmodule : tb_tlb
