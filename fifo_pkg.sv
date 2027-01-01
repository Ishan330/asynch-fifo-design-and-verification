// -----------------------------------------------------------------------------
// Class-based verification environment for the asynchronous FIFO.
// Only plain SystemVerilog testbench features are used:
//   classes, rand + constraints, mailboxes, fork/join_none, virtual interface.
//
//   generator --mailbox--> write_driver ----> DUT <---- read_driver
//                                              |
//   write_monitor --mailbox--+                 +-- read_monitor --mailbox--+
//                            v                                             v
//                                     scoreboard (queue = reference model)
// -----------------------------------------------------------------------------
package fifo_pkg;

  parameter int DATA_W    = 8;
  parameter int DEPTH     = 16;
  parameter int MAX_PRINT = 10;   // print only the first few errors
  parameter int MAX_ERR   = 20;   // stop the test early after this many errors

  // ------------------------------------------------------------ transaction
  // One transaction = what happens in ONE clock cycle on one side of the FIFO.
  //   en   : is winc / rinc asserted this cycle?
  //   data : write data (ignored on the read side)
  // 'prob' (non-random) sets the percent of cycles in which en = 1.
  class transaction;
    rand bit              en;
    rand bit [DATA_W-1:0] data;
    rand int unsigned     pick;
    int unsigned          prob = 50;

    constraint c_pick { pick < 100; }
    constraint c_en   { en == (pick < prob); }
  endclass

  // -------------------------------------------------------------- generator
  class generator;
    mailbox #(transaction) gen2drv;
    int unsigned prob  = 50;   // write-enable probability for the next batch
    int unsigned total = 0;    // transactions generated so far

    function new(mailbox #(transaction) gen2drv);
      this.gen2drv = gen2drv;
    endfunction

    task run(int unsigned n);
      repeat (n) begin
        transaction t = new();
        t.prob = prob;
        if (!t.randomize()) $fatal(1, "transaction randomize failed");
        gen2drv.put(t);
        total++;
      end
    endtask
  endclass

  // ----------------------------------------------------------- write driver
  // Drives one transaction per wclk cycle (on the falling edge, so the DUT
  // sees stable inputs at the rising edge). It does NOT look at wfull: it keeps
  // writing even when the FIFO is full, to test the overflow protection.
  class write_driver;
    virtual fifo_if vif;
    mailbox #(transaction) gen2drv;
    int unsigned sent = 0;

    function new(virtual fifo_if vif, mailbox #(transaction) gen2drv);
      this.vif     = vif;
      this.gen2drv = gen2drv;
    endfunction

    task run();
      transaction t;
      forever begin
        @(negedge vif.wclk);
        if (gen2drv.try_get(t)) begin
          vif.winc  = t.en;
          vif.wdata = t.data;
          sent++;
        end else begin
          vif.winc  = 1'b0;
        end
      end
    endtask
  endclass

  // ------------------------------------------------------------ read driver
  // Randomizes a fresh read-enable every rclk cycle. It does NOT look at
  // rempty either, so it also tries to read from an empty FIFO.
  class read_driver;
    virtual fifo_if vif;
    int unsigned prob = 50;    // read-enable probability (percent)

    function new(virtual fifo_if vif);
      this.vif = vif;
    endfunction

    task run();
      transaction t = new();
      forever begin
        @(negedge vif.rclk);
        t.prob = prob;
        if (!t.randomize()) $fatal(1, "transaction randomize failed");
        vif.rinc = t.en;
      end
    endtask
  endclass

  // ---------------------------------------------------------- write monitor
  // Watches the write port. A write is ACCEPTED only if winc=1 and wfull=0.
  class write_monitor;
    virtual fifo_if vif;
    mailbox #(transaction) mon2sb;
    int unsigned accepted          = 0;
    int unsigned overflow_attempts = 0;   // winc while full (must be ignored)

    function new(virtual fifo_if vif, mailbox #(transaction) mon2sb);
      this.vif    = vif;
      this.mon2sb = mon2sb;
    endfunction

    task run();
      forever begin
        @(posedge vif.wclk);
        if (vif.wrst_n && vif.winc) begin
          if (vif.wfull) begin
            overflow_attempts++;
          end else begin
            transaction t = new();
            t.data = vif.wdata;
            mon2sb.put(t);
            accepted++;
          end
        end
      end
    endtask
  endclass

  // ----------------------------------------------------------- read monitor
  // A read is ACCEPTED only if rinc=1 and rempty=0; rdata is the word read.
  class read_monitor;
    virtual fifo_if vif;
    mailbox #(transaction) mon2sb;
    int unsigned accepted           = 0;
    int unsigned underflow_attempts = 0;  // rinc while empty (must be ignored)

    function new(virtual fifo_if vif, mailbox #(transaction) mon2sb);
      this.vif    = vif;
      this.mon2sb = mon2sb;
    endfunction

    task run();
      forever begin
        @(posedge vif.rclk);
        if (vif.rrst_n && vif.rinc) begin
          if (vif.rempty) begin
            underflow_attempts++;
          end else begin
            transaction t = new();
            t.data = vif.rdata;
            mon2sb.put(t);
            accepted++;
          end
        end
      end
    endtask
  endclass

  // ------------------------------------------------------------- scoreboard
  // The queue 'q' is the reference model: every accepted write is pushed,
  // every accepted read must match the oldest entry (first in, first out).
  class scoreboard;
    mailbox #(transaction) wr_mb;
    mailbox #(transaction) rd_mb;
    bit [DATA_W-1:0] q[$];
    int unsigned checks  = 0;
    int unsigned errors  = 0;
    int unsigned max_occ = 0;

    function new(mailbox #(transaction) wr_mb, mailbox #(transaction) rd_mb);
      this.wr_mb = wr_mb;
      this.rd_mb = rd_mb;
    endfunction

    task run();
      fork
        // thread 1: accepted writes
        forever begin
          transaction t;
          wr_mb.get(t);
          q.push_back(t.data);
          if (q.size() > max_occ) max_occ = q.size();
          if (q.size() > DEPTH) begin
            errors++;
            if (errors <= MAX_PRINT)
              $display("[%0t] ERROR overflow: %0d entries stored, depth is %0d",
                       $time, q.size(), DEPTH);
          end
        end
        // thread 2: accepted reads
        forever begin
          transaction t;
          bit [DATA_W-1:0] exp;
          rd_mb.get(t);
          if (q.size() == 0) begin
            errors++;
            if (errors <= MAX_PRINT)
              $display("[%0t] ERROR underflow: read accepted but FIFO holds no data (got %0h)",
                       $time, t.data);
          end else begin
            exp = q.pop_front();
            checks++;
            if (t.data !== exp) begin
              errors++;
              if (errors <= MAX_PRINT)
                $display("[%0t] ERROR data mismatch: expected %0h, got %0h",
                         $time, exp, t.data);
            end
          end
        end
      join_none
    endtask
  endclass

  // ------------------------------------------------------------ environment
  class environment;
    virtual fifo_if vif;
    mailbox #(transaction) gen2drv, wmon2sb, rmon2sb;
    generator     gen;
    write_driver  wdrv;
    read_driver   rdrv;
    write_monitor wmon;
    read_monitor  rmon;
    scoreboard    sb;

    function new(virtual fifo_if vif);
      this.vif = vif;
      gen2drv = new();
      wmon2sb = new();
      rmon2sb = new();
      gen  = new(gen2drv);
      wdrv = new(vif, gen2drv);
      rdrv = new(vif);
      wmon = new(vif, wmon2sb);
      rmon = new(vif, rmon2sb);
      sb   = new(wmon2sb, rmon2sb);
    endfunction

    task start();
      fork
        wdrv.run();
        rdrv.run();
        wmon.run();
        rmon.run();
        sb.run();
      join_none
    endtask

    // Wait until everything written has been read back and the FIFO has been
    // reported empty for 30 consecutive read-clock cycles.
    task wait_drain();
      int unsigned calm = 0;
      while (calm < 30 && sb.errors < MAX_ERR) begin
        @(posedge vif.rclk);
        if (vif.rempty && sb.q.size() == 0) calm++;
        else                                calm = 0;
      end
    endtask

    // One test phase: 'n' write-clock cycles with the given probabilities (%),
    // then the reader is set to 100% so the FIFO is drained completely.
    task run_phase(string name, int unsigned n, int unsigned wr_prob, int unsigned rd_prob);
      if (sb.errors >= MAX_ERR) return;   // already failing, skip the rest
      $display("[%0t] phase %-10s : %0d write cycles, write prob %0d%%, read prob %0d%%",
               $time, name, n, wr_prob, rd_prob);
      gen.prob  = wr_prob;
      rdrv.prob = rd_prob;
      gen.run(n);
      wait (wdrv.sent == gen.total);
      rdrv.prob = 100;
      wait_drain();
    endtask

    function bit report();
      bit pass;
      $display("--------------------------------------------------------------");
      $display("accepted writes    : %0d", wmon.accepted);
      $display("accepted reads     : %0d", rmon.accepted);
      $display("overflow attempts  : %0d (ignored by DUT)", wmon.overflow_attempts);
      $display("underflow attempts : %0d (ignored by DUT)", rmon.underflow_attempts);
      $display("data checks done   : %0d", sb.checks);
      $display("max occupancy      : %0d / %0d", sb.max_occ, DEPTH);
      $display("errors             : %0d", sb.errors);
      pass = (sb.errors == 0) && (sb.checks > 0) &&
             (wmon.accepted == rmon.accepted) && (sb.max_occ == DEPTH) &&
             (wmon.overflow_attempts > 0) && (rmon.underflow_attempts > 0);
      if (sb.max_occ != DEPTH)
        $display("NOTE: FIFO never became full - stimulus did not reach the corner case");
      if (wmon.accepted != rmon.accepted)
        $display("NOTE: writes and reads do not match - data left in the FIFO or lost");
      if (pass) $display("TEST PASSED");
      else      $display("TEST FAILED");
      $display("--------------------------------------------------------------");
      return pass;
    endfunction
  endclass

endpackage
