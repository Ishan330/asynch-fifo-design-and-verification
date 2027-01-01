// Top module: clocks, reset, DUT, and the test sequence (phases).
`timescale 1ns/1ps

module tb_top;
  import fifo_pkg::*;

  parameter int WCLK_T = 10;   // write clock period (ns)
  parameter int RCLK_T = 14;   // read  clock period (ns)
  parameter int BUG    = 0;    // 0 = clean DUT, 1..3 = injected bugs

  logic wclk = 0;
  logic rclk = 0;
  always #(WCLK_T/2.0) wclk = ~wclk;
  always #(RCLK_T/2.0) rclk = ~rclk;

  fifo_if #(.DATA_W(DATA_W)) vif (wclk, rclk);

  async_fifo #(.DATA_W(DATA_W), .ADDR_W(4), .BUG(BUG)) dut (
    .wclk   (wclk),
    .wrst_n (vif.wrst_n),
    .winc   (vif.winc),
    .wdata  (vif.wdata),
    .wfull  (vif.wfull),
    .rclk   (rclk),
    .rrst_n (vif.rrst_n),
    .rinc   (vif.rinc),
    .rdata  (vif.rdata),
    .rempty (vif.rempty)
  );

  environment env;
  bit ok;

  initial begin
    // reset
    vif.wrst_n = 0;  vif.rrst_n = 0;
    vif.winc   = 0;  vif.rinc   = 0;  vif.wdata = '0;
    repeat (5) @(posedge wclk);
    vif.wrst_n = 1;
    repeat (2) @(posedge rclk);
    vif.rrst_n = 1;
    repeat (2) @(posedge wclk);

    env = new(vif);
    env.start();

    //                 name        cycles  write%  read%
    env.run_phase("fill_full",       40,    100,     0);  // fill to exactly full, overflow attempts
    env.run_phase("fill_slowrd",    300,     90,    10);  // fast writer, slow reader
    env.run_phase("drain_fastrd",   300,     15,    90);  // slow writer, fast reader, underflow attempts
    env.run_phase("balanced",      1000,     50,    50);  // random mix

    ok = env.report();
    $finish;
  end

  // safety net: stop a hung simulation
  initial begin
    #5_000_000;
    $display("TEST FAILED (timeout)");
    $finish;
  end
endmodule
