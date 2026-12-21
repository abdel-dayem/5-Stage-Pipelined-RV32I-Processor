// ============================================================
// slow_mem.sv — Backing memory with realistic access latency.
//
// A wrapper around dmem (which answers instantly) that makes every
// request take several cycles, so a cache has something to hide.
//
// Protocol (same for the cache and for the "no cache" baseline):
//   * The requester raises req_valid and HOLDS the request stable.
//   * resp_ready goes high in the cycle the request completes.
//     In that same cycle resp_rdata is valid and (for a write) the
//     write happens at the clock edge. The requester drops/changes
//     the request in the next cycle.
//   * resp_ready is 0 when req_valid is 0.
//
// Timing:
//   LATENCY        cycles for a "random" access (row miss).
//   BURST_LATENCY  cycles for a READ of the word right after the word
//                  that completed in the previous cycle (addr + 4).
//                  This models a burst: the cache line fill pays
//                  LATENCY once, then BURST_LATENCY per extra word.
//   LATENCY = 1 means "ideal memory" (same as using dmem directly).
// ============================================================
module slow_mem #(
    parameter int LATENCY       = 8,
    parameter int BURST_LATENCY = 1,
    parameter int BYTES         = 16384
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        req_valid,
    input  logic        req_we,
    input  logic [31:0] req_addr,
    input  logic [31:0] req_wdata,
    input  logic [1:0]  req_size,       // 00 byte, 01 half, 10 word
    input  logic        req_unsigned,
    output logic [31:0] resp_rdata,
    output logic        resp_ready
);

  localparam logic [15:0] FULL_WAIT  = 16'(LATENCY - 1);
  localparam logic [15:0] BURST_WAIT = 16'(BURST_LATENCY - 1);

  logic [15:0] cnt_q;          // cycles already spent on the current request
  logic        seq_mode_q;     // current request was classified as a burst beat
  logic        seq_valid_q;    // a read completed in the previous cycle
  logic [31:0] seq_addr_q;     // ... at this address

  logic is_seq, cur_seq, done;

  assign is_seq  = seq_valid_q && !req_we && (req_addr == seq_addr_q + 32'd4);
  assign cur_seq = (cnt_q == 16'd0) ? is_seq : seq_mode_q;
  assign done    = (cnt_q == (cur_seq ? BURST_WAIT : FULL_WAIT));

  assign resp_ready = req_valid && done;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cnt_q       <= 16'd0;
      seq_mode_q  <= 1'b0;
      seq_valid_q <= 1'b0;
      seq_addr_q  <= 32'd0;
    end else begin
      if (req_valid && !done) begin
        cnt_q <= cnt_q + 16'd1;
        if (cnt_q == 16'd0) seq_mode_q <= is_seq;
      end else begin
        cnt_q <= 16'd0;
      end
      seq_valid_q <= req_valid && done && !req_we;
      seq_addr_q  <= req_addr;
    end
  end

  // The write is performed exactly once: in the completing cycle.
  dmem #(.BYTES(BYTES)) dmem_inst (
      .clk        (clk),
      .addr       (req_addr),
      .wdata      (req_wdata),
      .we         (req_valid && req_we && done),
      .size       (req_size),
      .is_unsigned(req_unsigned),
      .rdata      (resp_rdata)
  );

endmodule : slow_mem
