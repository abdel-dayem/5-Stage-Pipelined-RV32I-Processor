// ============================================================
// tb_cache.sv — Stand-alone self-checking testbench for cache.sv
// Run with:  make cache_unit
//
// Wires  [this TB] -> cache -> slow_mem(dmem)  and checks:
//   1. Directed tests: exact hit/miss counters and exact stall cycles.
//   2. Random test: every load is compared with a reference memory,
//      for all sizes (lb/lbu/lh/lhu/lw, sb/sh/sw).
//   3. At the end: memory == reference model (write-through works)
//      and every valid cache line == memory (cache is coherent).
// ============================================================
`timescale 1ns/1ps

module tb_cache #(
    parameter int LAT   = 8,   // slow_mem random-access latency
    parameter int BURST = 1    // slow_mem burst-beat latency
);

  logic clk   = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk <= ~clk;

  // CPU side
  logic        req_valid = 1'b0;
  logic        req_we    = 1'b0;
  logic [31:0] req_addr  = '0;
  logic [31:0] req_wdata = '0;
  logic [1:0]  req_size  = '0;
  logic        req_unsigned = 1'b0;
  logic [31:0] resp_rdata;
  logic        resp_ready;

  // Cache <-> memory
  logic        m_valid, m_we, m_ready;
  logic [31:0] m_addr, m_wdata, m_rdata;
  logic [1:0]  m_size;

  logic [31:0] load_hit_cnt, load_miss_cnt, store_hit_cnt, store_miss_cnt;

  cache #(.NUM_SETS(16), .BLOCK_SIZE(16), .ASSOC(1)) dut (
      .clk(clk), .rst_n(rst_n),
      .req_valid(req_valid), .req_we(req_we), .req_addr(req_addr),
      .req_wdata(req_wdata), .req_size(req_size), .req_unsigned(req_unsigned),
      .resp_rdata(resp_rdata), .resp_ready(resp_ready),
      .mem_req_valid(m_valid), .mem_req_we(m_we), .mem_req_addr(m_addr),
      .mem_req_wdata(m_wdata), .mem_req_size(m_size),
      .mem_resp_rdata(m_rdata), .mem_resp_ready(m_ready),
      .load_hit_cnt(load_hit_cnt), .load_miss_cnt(load_miss_cnt),
      .store_hit_cnt(store_hit_cnt), .store_miss_cnt(store_miss_cnt)
  );

  slow_mem #(.LATENCY(LAT), .BURST_LATENCY(BURST), .BYTES(16384)) mem (
      .clk(clk), .rst_n(rst_n),
      .req_valid(m_valid), .req_we(m_we), .req_addr(m_addr),
      .req_wdata(m_wdata), .req_size(m_size), .req_unsigned(1'b0),
      .resp_rdata(m_rdata), .resp_ready(m_ready)
  );

  // ---------------- reference model ----------------
  logic [7:0] ref_mem [0:16383];
  int errors = 0;
  int n_loads = 0, n_stores = 0;

  function automatic logic [31:0] ref_load(input logic [31:0] a,
                                           input logic [1:0] size,
                                           input logic uns);
    logic [7:0]  b;
    logic [15:0] h;
    logic [31:0] w;
    begin
      b = ref_mem[a[13:0]];
      h = {ref_mem[a[13:0] + 14'd1], ref_mem[a[13:0]]};
      w = {ref_mem[a[13:0] + 14'd3], ref_mem[a[13:0] + 14'd2],
           ref_mem[a[13:0] + 14'd1], ref_mem[a[13:0]]};
      case (size)
        2'b00:   ref_load = uns ? {24'd0, b} : {{24{b[7]}}, b};
        2'b01:   ref_load = uns ? {16'd0, h} : {{16{h[15]}}, h};
        default: ref_load = w;
      endcase
    end
  endfunction

  task automatic ref_store(input logic [31:0] a, input logic [31:0] d,
                           input logic [1:0] size);
    begin
      ref_mem[a[13:0]] = d[7:0];
      if (size >= 2'b01) ref_mem[a[13:0] + 14'd1] = d[15:8];
      if (size == 2'b10) begin
        ref_mem[a[13:0] + 14'd2] = d[23:16];
        ref_mem[a[13:0] + 14'd3] = d[31:24];
      end
    end
  endtask

  // ---------------- driver ----------------
  // Presents one request, holds it until resp_ready (like the pipeline does),
  // returns the number of cycles it was NOT ready (= pipeline stall cycles).
  // Inputs only change on the falling edge, so there are no races.
  int last_stalls;

  task automatic access(input logic we, input logic [31:0] addr,
                        input logic [31:0] wdata, input logic [1:0] size,
                        input logic uns, output logic [31:0] rdata);
    int stalls;
    begin
      @(negedge clk);
      req_valid = 1'b1; req_we = we; req_addr = addr;
      req_wdata = wdata; req_size = size; req_unsigned = uns;
      stalls = 0;
      #1;
      while (!resp_ready) begin
        stalls++;
        @(negedge clk);
        #1;
      end
      rdata = resp_rdata;
      @(posedge clk);          // the transaction completes at this edge
      #1;                      // let the flip-flops settle before anyone reads counters
      last_stalls = stalls;
      if (we) begin ref_store(addr, wdata, size); n_stores++; end
      else    n_loads++;
    end
  endtask

  task automatic idle(input int n);
    begin
      @(negedge clk);
      req_valid = 1'b0;
      repeat (n) @(negedge clk);
    end
  endtask

  task automatic do_load(input logic [31:0] addr, input logic [1:0] size,
                         input logic uns);
    logic [31:0] got, exp;
    begin
      access(1'b0, addr, 32'd0, size, uns, got);
      exp = ref_load(addr, size, uns);
      if (got !== exp) begin
        $error("LOAD  addr=%08h size=%0d uns=%0b got=%08h exp=%08h",
               addr, size, uns, got, exp);
        errors++;
      end
    end
  endtask

  task automatic do_store(input logic [31:0] addr, input logic [31:0] data,
                          input logic [1:0] size);
    logic [31:0] dummy;
    begin
      access(1'b1, addr, data, size, 1'b0, dummy);
    end
  endtask

  task automatic expect_counts(input string name, input int lh, input int lm,
                               input int sh, input int sm);
    begin
      if (load_hit_cnt !== lh || load_miss_cnt !== lm ||
          store_hit_cnt !== sh || store_miss_cnt !== sm) begin
        $error("[%s] counters: load hit/miss=%0d/%0d store hit/miss=%0d/%0d  (expected %0d/%0d %0d/%0d)",
               name, load_hit_cnt, load_miss_cnt, store_hit_cnt, store_miss_cnt,
               lh, lm, sh, sm);
        errors++;
      end
    end
  endtask

  task automatic expect_stalls(input string name, input int exp);
    begin
      if (last_stalls !== exp) begin
        $error("[%s] stall cycles = %0d, expected %0d", name, last_stalls, exp);
        errors++;
      end
    end
  endtask

  // ---------------- tests ----------------
  localparam int MISS_STALLS  = 1 + LAT + 3 * BURST;  // detect + first word + 3 burst beats
  localparam int STORE_STALLS = LAT - 1;              // no write buffer

  logic [31:0] A, tmp;

  initial begin
    $dumpfile("cache_dump.vcd");
    $dumpvars(0, tb_cache);

    for (int i = 0; i < 16384; i++) ref_mem[i] = 8'd0;

    rst_n = 1'b0;
    repeat (3) @(posedge clk);
    rst_n = 1'b1;
    idle(2);

    // ---------- 1. directed ----------
    A = 32'h0000_1000;                       // index 0, tag 0x10

    do_store(A, 32'hDEADBEEF, 2'b10);        // store to uncached line: miss, no allocate
    expect_counts("store miss", 0, 0, 0, 1);
    expect_stalls("store stall", STORE_STALLS);

    do_load(A, 2'b10, 1'b0);                 // cold load miss -> fill
    expect_counts("cold load miss", 0, 1, 0, 1);
    expect_stalls("miss penalty", MISS_STALLS);

    do_load(A, 2'b10, 1'b0);                 // same word: hit
    expect_counts("hit same word", 1, 1, 0, 1);
    expect_stalls("hit costs 0", 0);

    do_load(A + 32'd12, 2'b10, 1'b0);        // last word of the same line: hit (spatial locality)
    expect_counts("hit other word", 2, 1, 0, 1);

    do_load(A + 32'h100, 2'b10, 1'b0);       // same index, other tag: conflict miss
    expect_counts("conflict miss", 2, 2, 0, 1);

    do_load(A, 2'b10, 1'b0);                 // evicted by the line above: miss again
    expect_counts("thrash", 2, 3, 0, 1);

    do_store(A + 32'd1, 32'h0000_0055, 2'b00);   // sb hit: cache copy updated + memory
    expect_counts("sb hit", 2, 3, 1, 1);
    do_load(A, 2'b10, 1'b0);                 // must see the new byte (hit)
    do_load(A + 32'd1, 2'b00, 1'b0);         // lb
    do_load(A + 32'd1, 2'b00, 1'b1);         // lbu
    expect_counts("after sb", 5, 3, 1, 1);

    do_store(A + 32'd2, 32'h0000_8123, 2'b01);   // sh
    do_load(A + 32'd2, 2'b01, 1'b0);         // lh (negative)
    do_load(A + 32'd2, 2'b01, 1'b1);         // lhu
    do_load(A, 2'b10, 1'b0);

    // sub-word loads of a negative byte/half
    do_store(A + 32'd4, 32'h0000_00F0, 2'b00);
    do_load(A + 32'd4, 2'b00, 1'b0);         // lb  -> 0xFFFFFFF0
    do_load(A + 32'd4, 2'b00, 1'b1);         // lbu -> 0x000000F0

    // back-to-back requests (no idle cycle between them) and idle gaps
    for (int i = 0; i < 4; i++) do_load(A + 32'(4 * i), 2'b10, 1'b0);
    idle(3);
    for (int i = 0; i < 4; i++) do_load(32'h0000_2000 + 32'(4 * i), 2'b10, 1'b0);

    if (errors == 0) $display("tb_cache: directed tests PASS");

    // ---------- 2. random ----------
    for (int n = 0; n < 30000; n++) begin
      logic [1:0]  size;
      logic [31:0] addr;
      logic [31:0] data;
      int          k;
      size = 2'($urandom_range(0, 2));
      k    = $urandom_range(0, 9);
      if (k < 7)   // hot set: 4 lines that all map to the same index + neighbours
        addr = 32'h0000_1000 + 32'($urandom_range(0, 3)) * 32'h100 + 32'($urandom_range(0, 15));
      else if (k < 9)
        addr = 32'h0000_1010 + 32'($urandom_range(0, 47));   // other indexes
      else
        addr = 32'($urandom_range(0, 16383));                // anywhere
      addr = addr & ~(size == 2'b10 ? 32'd3 : size == 2'b01 ? 32'd1 : 32'd0);
      data = $urandom;
      if ($urandom_range(0, 99) < 25) do_store(addr, data, size);
      else do_load(addr, size, 1'($urandom_range(0, 1)));
      if ($urandom_range(0, 9) == 0) idle($urandom_range(1, 3));
    end

    idle(2);

    // ---------- 3. final consistency ----------
    if (load_hit_cnt + load_miss_cnt !== 32'(n_loads)) begin
      $error("loads issued %0d but hit+miss = %0d", n_loads, load_hit_cnt + load_miss_cnt);
      errors++;
    end
    if (store_hit_cnt + store_miss_cnt !== 32'(n_stores)) begin
      $error("stores issued %0d but hit+miss = %0d", n_stores, store_hit_cnt + store_miss_cnt);
      errors++;
    end
    for (int i = 0; i < 16384; i++) begin
      if (mem.dmem_inst.mem[i] !== ref_mem[i]) begin
        if (errors < 20) $error("memory byte %0d: got %02h exp %02h", i, mem.dmem_inst.mem[i], ref_mem[i]);
        errors++;
      end
    end
    for (int s = 0; s < 16; s++) begin
      if (dut.valid_arr[s]) begin
        for (int w = 0; w < 4; w++) begin
          logic [31:0] a;
          a = {dut.tag_arr[s], 4'(s), 2'(w), 2'b00};
          if (dut.data_arr[s][w] !== ref_load(a, 2'b10, 1'b0)) begin
            $error("cache line %0d word %0d (addr %08h) = %08h, memory has %08h",
                   s, w, a, dut.data_arr[s][w], ref_load(a, 2'b10, 1'b0));
            errors++;
          end
        end
      end
    end

    $display("tb_cache: LAT=%0d BURST=%0d  loads=%0d (hit %0d / miss %0d, hit rate %0.1f%%)  stores=%0d (hit %0d / miss %0d)",
             LAT, BURST, n_loads, load_hit_cnt, load_miss_cnt,
             100.0 * real'(load_hit_cnt) / real'(load_hit_cnt + load_miss_cnt),
             n_stores, store_hit_cnt, store_miss_cnt);
    if (errors == 0) $display("tb_cache: PASS");
    else             $fatal(1, "tb_cache: FAIL (%0d errors)", errors);
    $finish;
  end

  // watchdog
  initial begin
    #(50_000_000);
    $fatal(1, "tb_cache: TIMEOUT");
  end

endmodule : tb_cache
