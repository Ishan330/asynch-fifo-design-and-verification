#!/usr/bin/env bash
# Usage:  ./run.sh [BUG] [WCLK_T] [RCLK_T]
#   BUG    : 0 = clean design (default), 1/2/3 = injected bugs
#   WCLK_T : write clock period in ns (default 10)
#   RCLK_T : read  clock period in ns (default 14)
# Needs Verilator 5 (or use the same files on EDA Playground / Vivado xsim).
set -e
BUG=${1:-0}; WT=${2:-10}; RT=${3:-14}
OUT=${MDIR:-build_bug${BUG}_w${WT}_r${RT}}
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
  --top-module tb_top -GBUG=$BUG -GWCLK_T=$WT -GRCLK_T=$RT -Mdir "$OUT" \
  rtl/async_fifo.sv tb/fifo_if.sv tb/fifo_pkg.sv tb/tb_top.sv > "$OUT.build.log" 2>&1
"$OUT/Vtb_top"
