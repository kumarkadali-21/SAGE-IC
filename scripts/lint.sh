#!/usr/bin/env bash
# Lint + synthesis sanity checks. Fails on ANY Verilator -Wall warning,
# any inferred latch, or any Yosys "check" problem.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v verilator >/dev/null || { echo "ERROR: verilator not found"; exit 2; }

for top in sage_ic_top sage_ic_core; do
  verilator --lint-only -Wall --top-module "$top" rtl/*.v
  echo "verilator -Wall: $top clean"
done

if command -v yosys >/dev/null; then
  mkdir -p build/log
  yosys -p "read_verilog -sv rtl/*.v; synth -flatten -top sage_ic_top; check -assert; \
            select -assert-none t:\$dlatch t:\$_DLATCH_*; stat" > build/log/yosys_lint.log 2>&1 \
    || { echo "yosys: FAILED (see build/log/yosys_lint.log)"; exit 1; }
  echo "yosys: no latches, no multiple drivers, 0 check problems"
  # last statistics block = the final flattened design
  awk '/Printing statistics/{b=""} {b=b $0 "\n"} END{printf "%s", b}' build/log/yosys_lint.log \
    | grep -E "Number of cells|_DFF" | sed 's/^ */  /'
else
  echo "yosys not found: skipped synthesis checks"
fi
