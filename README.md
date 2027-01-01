# Asynchronous FIFO: Design and SystemVerilog Verification

A parameterized **16 x 8 asynchronous FIFO** (gray-coded pointers, 2-flop synchronizers) and a
**class-based SystemVerilog testbench** with a queue-based scoreboard. The testbench uses plain
SystemVerilog only (classes, `rand` with constraints, mailboxes, `fork/join_none`, virtual interface). No UVM.

## Features

- Independent write and read clocks (clock-domain crossing)
- Gray-coded pointers with an extra MSB to tell full from empty
- 2-flop synchronizers for both pointers
- Layered testbench: transaction, generator, drivers, monitors, scoreboard, environment
- Constrained-random stimulus with adjustable write/read probability per test phase
- Deliberate overflow and underflow attempts to check the DUT ignores them
- Bug injection (`BUG` parameter) to prove the testbench detects faulty designs

## Project structure

```
rtl/async_fifo.sv      DUT (BUG parameter: 0 = clean, 1 to 3 = injected bugs)
tb/fifo_if.sv          interface (both clocks, both ports)
tb/fifo_pkg.sv         transaction, generator, drivers, monitors, scoreboard, environment
tb/tb_top.sv           clocks, reset, DUT instance, test phases
run.sh                 build and run script (Verilator)
```

## Testbench architecture

```
generator --mailbox--> write_driver --> [ DUT ] <-- read_driver
                                          |
        write_monitor --mailbox--+        +-- read_monitor --mailbox--+
                                 v                                    v
                          scoreboard (queue = reference model)
```

## Test phases

| Phase | Write % | Read % | Purpose |
|---|---|---|---|
| fill_full | 100 | 0 | fill the FIFO, many overflow attempts |
| fill_slowrd | 90 | 10 | fast writer, slow reader |
| drain_fastrd | 15 | 90 | slow writer, fast reader, underflow attempts |
| balanced | 50 | 50 | random mix |

After each phase the reader runs at 100% until the FIFO is empty.

## What the scoreboard checks

1. Every accepted read returns the oldest accepted write (FIFO order and data integrity).
2. Overflow: more entries than the depth would be stored.
3. Underflow: a read is accepted while the reference model holds no data.
4. End of test: accepted writes equal accepted reads, the FIFO was seen full,
   and both overflow and underflow attempts happened.

## Injected bugs

| `BUG` | Defect |
|---|---|
| 1 | full compare inverts only the MSB |
| 2 | empty flag uses the current instead of the next read pointer (one cycle late) |
| 3 | read pointer advances on a read while empty |

## How to run

The testbench needs a simulator with SystemVerilog class support (not Icarus Verilog).

**Vivado xsim**

```
xvlog -sv rtl/async_fifo.sv tb/fifo_if.sv tb/fifo_pkg.sv tb/tb_top.sv
xelab tb_top -s sim
xsim sim -runall
```

Run with a bug injected: `xelab tb_top -generic_top BUG=1 -s sim` (also 2 and 3).

**Verilator 5**

```
./run.sh              # clean design
./run.sh 1            # bug 1
./run.sh 0 14 10      # clean design, write clock 14 ns, read clock 10 ns
```

**EDA Playground**: paste the files in compile order (`async_fifo.sv`, `fifo_if.sv`, `fifo_pkg.sv`,
`tb_top.sv`) into the testbench pane, choose a simulator with SV class support, and set the top module to `tb_top`.

## Observed results

| Run | Result | Scoreboard reports |
|---|---|---|
| Clean design (`BUG=0`) | `TEST PASSED` | 0 errors, every written word read back in order, FIFO reached full, overflow and underflow attempts ignored |
| `BUG=1` | `TEST FAILED` | overflow and data mismatch errors |
| `BUG=2` | `TEST FAILED` | underflow errors |
| `BUG=3` | `TEST FAILED` | underflow and data mismatch errors |

## Tools used

- SystemVerilog (RTL and class-based testbench)
- Xilinx Vivado (xsim) for simulation
- Verilator 5
- VS Code
- Git and GitHub
