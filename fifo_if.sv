// Interface bundling every DUT signal. The two clocks come from the top module.
interface fifo_if #(parameter int DATA_W = 8) (input logic wclk, input logic rclk);
  // write side
  logic              wrst_n;
  logic              winc;
  logic [DATA_W-1:0] wdata;
  logic              wfull;
  // read side
  logic              rrst_n;
  logic              rinc;
  logic [DATA_W-1:0] rdata;
  logic              rempty;
endinterface
