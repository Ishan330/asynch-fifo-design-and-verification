// -----------------------------------------------------------------------------
// Asynchronous FIFO (gray-coded pointers + 2-flop synchronizers)
//
//   - Write side runs on wclk, read side runs on rclk (unrelated clocks).
//   - Pointers are ADDR_W+1 bits wide: the extra MSB tells "full" from "empty".
//   - Pointers cross clock domains in GRAY code, through 2 flip-flops.
//   - wfull  is generated in the write domain, rempty in the read domain.
//   - Read data is combinational from the memory (no read latency).
//
//   BUG parameter (used only to demonstrate that the testbench catches bugs):
//     0 = correct design
//     1 = full comparison is wrong (only the MSB is inverted)   -> overflow
//     2 = empty flag is computed from the CURRENT read pointer   -> underflow
//         instead of the NEXT one, so it is one cycle late
//     3 = read pointer advances on a read while empty            -> skipped data
// -----------------------------------------------------------------------------
module async_fifo #(
    parameter int DATA_W = 8,
    parameter int ADDR_W = 4,          // depth = 2**ADDR_W
    parameter int BUG    = 0
) (
    // write domain
    input  logic              wclk,
    input  logic              wrst_n,
    input  logic              winc,
    input  logic [DATA_W-1:0] wdata,
    output logic              wfull,
    // read domain
    input  logic              rclk,
    input  logic              rrst_n,
    input  logic              rinc,
    output logic [DATA_W-1:0] rdata,
    output logic              rempty
);

  localparam int DEPTH = 1 << ADDR_W;

  logic [DATA_W-1:0] mem [0:DEPTH-1];

  // pointers (binary for addressing, gray for crossing)
  logic [ADDR_W:0] wbin, wbin_next, wgray, wgray_next;
  logic [ADDR_W:0] rbin, rbin_next, rgray, rgray_next;

  // synchronizers
  logic [ADDR_W:0] wq1_rptr, wq2_rptr;   // read  pointer seen in the write domain
  logic [ADDR_W:0] rq1_wptr, rq2_wptr;   // write pointer seen in the read domain

  logic wfull_val, rempty_val;
  logic wen, ren;

  // ---------------------------------------------------------------- write side
  assign wen        = winc & ~wfull;
  assign wbin_next  = wbin + (ADDR_W+1)'(wen);
  assign wgray_next = (wbin_next >> 1) ^ wbin_next;

  // full: next write gray pointer equals read pointer with the top two bits inverted
  generate
    if (BUG == 1) begin : g_full_bug
      assign wfull_val = (wgray_next == {~wq2_rptr[ADDR_W], wq2_rptr[ADDR_W-1:0]});
    end else begin : g_full_ok
      assign wfull_val = (wgray_next == {~wq2_rptr[ADDR_W:ADDR_W-1], wq2_rptr[ADDR_W-2:0]});
    end
  endgenerate

  always_ff @(posedge wclk or negedge wrst_n) begin
    if (!wrst_n) begin
      wbin  <= '0;
      wgray <= '0;
      wfull <= 1'b0;
    end else begin
      wbin  <= wbin_next;
      wgray <= wgray_next;
      wfull <= wfull_val;
    end
  end

  always_ff @(posedge wclk) begin
    if (wen) mem[wbin[ADDR_W-1:0]] <= wdata;
  end

  // read pointer -> write domain
  always_ff @(posedge wclk or negedge wrst_n) begin
    if (!wrst_n) {wq2_rptr, wq1_rptr} <= '0;
    else         {wq2_rptr, wq1_rptr} <= {wq1_rptr, rgray};
  end

  // ----------------------------------------------------------------- read side
  generate
    if (BUG == 3) begin : g_ren_bug
      assign ren = rinc;                 // not gated by empty
    end else begin : g_ren_ok
      assign ren = rinc & ~rempty;
    end
  endgenerate

  assign rbin_next  = rbin + (ADDR_W+1)'(ren);
  assign rgray_next = (rbin_next >> 1) ^ rbin_next;

  // empty: next read gray pointer equals the synchronized write gray pointer
  generate
    if (BUG == 2) begin : g_empty_bug
      assign rempty_val = (rgray == rq2_wptr);        // uses current pointer: one cycle late
    end else begin : g_empty_ok
      assign rempty_val = (rgray_next == rq2_wptr);
    end
  endgenerate

  always_ff @(posedge rclk or negedge rrst_n) begin
    if (!rrst_n) begin
      rbin   <= '0;
      rgray  <= '0;
      rempty <= 1'b1;
    end else begin
      rbin   <= rbin_next;
      rgray  <= rgray_next;
      rempty <= rempty_val;
    end
  end

  assign rdata = mem[rbin[ADDR_W-1:0]];

  // write pointer -> read domain
  always_ff @(posedge rclk or negedge rrst_n) begin
    if (!rrst_n) {rq2_wptr, rq1_wptr} <= '0;
    else         {rq2_wptr, rq1_wptr} <= {rq1_wptr, wgray};
  end

endmodule
