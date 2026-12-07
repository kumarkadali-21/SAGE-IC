#!/usr/bin/env bash
# Run the complete SAGE-IC verification suite.
#   ./scripts/simulate.sh          quick regression (~1 min)
#   ./scripts/simulate.sh --full   adds the exhaustive 2^24 colour sweep and the
#                                  long random scenario (~2-3 min)
#   ./scripts/simulate.sh --gate   also re-runs the system benches on the
#                                  Yosys-synthesised gate-level netlist
set -uo pipefail
cd "$(dirname "$0")/.."
FULL=0; GATE=0
for a in "$@"; do
  case "$a" in
    --full) FULL=1 ;;
    --gate) GATE=1 ;;
    *) echo "unknown option $a"; exit 2 ;;
  esac
done
command -v iverilog >/dev/null || { echo "ERROR: install iverilog (sudo apt install iverilog)"; exit 2; }
command -v python3  >/dev/null || { echo "ERROR: python3 not found"; exit 2; }

mkdir -p build/vec build/log
FAILS=0
run() {   # run <name> <log> <cmd...>
  local name=$1 log=$2; shift 2
  if "$@" > "build/log/$log.log" 2>&1 && grep -q "^PASS" "build/log/$log.log"; then
    echo "PASS $name$(grep -m1 -E '^PASS' "build/log/$log.log" | sed -E 's/^PASS [^ (]+//')"
  else
    echo "FAIL $name   (see build/log/$log.log)"; grep -E "ERROR|FAIL" "build/log/$log.log" | head -5
    FAILS=$((FAILS+1))
  fi
}

echo "== Python reference model"
run sage_model model python3 -I verification/sage_model.py
python3 -I verification/gen_seg_vectors.py build/vec >/dev/null
if [ $FULL -eq 1 ]; then
  python3 -I verification/gen_vectors.py --out build/vec
else
  python3 -I verification/gen_vectors.py --out build/vec --quick
fi

echo "== Unit testbenches"
IV="iverilog -g2012 -Wall"
SEGARG="+QUICK"; [ $FULL -eq 1 ] && SEGARG=""
$IV -o build/tb_colour_segmenter rtl/colour_segmenter.v tb/tb_colour_segmenter.v 2>/dev/null
run tb_colour_segmenter seg vvp -n build/tb_colour_segmenter +VEC=build/vec $SEGARG
$IV -o build/tb_pixel_interface rtl/pixel_interface.v tb/tb_pixel_interface.v 2>/dev/null
run tb_pixel_interface pif vvp -n build/tb_pixel_interface
$IV -o build/tb_zone_accumulator rtl/zone_accumulator.v tb/tb_zone_accumulator.v 2>/dev/null
run tb_zone_accumulator acc vvp -n build/tb_zone_accumulator
$IV -o build/tb_parameterized_geometry rtl/pixel_interface.v rtl/colour_segmenter.v rtl/zone_accumulator.v tb/tb_parameterized_geometry.v 2>/dev/null
run tb_parameterized_geometry geometry vvp -n build/tb_parameterized_geometry
$IV -o build/tb_sage_controller rtl/sage_controller.v tb/tb_sage_controller.v 2>/dev/null
run tb_sage_controller ctrl vvp -n build/tb_sage_controller
$IV -o build/tb_pulse_generator rtl/pulse_generator.v tb/tb_pulse_generator.v 2>/dev/null
run tb_pulse_generator pulse vvp -n build/tb_pulse_generator
$IV -o build/tb_fault_manager rtl/sync_2ff.v rtl/fault_manager.v tb/tb_fault_manager.v 2>/dev/null
run tb_fault_manager fault vvp -n build/tb_fault_manager

echo "== System testbenches"
$IV -o build/tb_sage_ic_top rtl/*.v tb/tb_sage_ic_top.v 2>/dev/null
run tb_sage_ic_top top vvp -n build/tb_sage_ic_top
$IV -o build/tb_sage_ic_regress rtl/*.v tb/tb_sage_ic_regress.v 2>/dev/null
run tb_sage_ic_regress regress vvp -n build/tb_sage_ic_regress +VEC=build/vec

if [ $GATE -eq 1 ]; then
  echo "== Gate-level (Yosys generic cells)"
  command -v yosys >/dev/null || { echo "ERROR: yosys not found"; exit 2; }
  mkdir -p build/gl
  SIMC=""
  for d in "$(yosys-config --datdir 2>/dev/null)" "$(dirname "$(command -v yosys)")/../share/yosys" \
           /usr/share/yosys /usr/local/share/yosys; do
    [ -n "$d" ] && [ -f "$d/simcells.v" ] && { SIMC="$d/simcells.v"; break; }
  done
  [ -n "$SIMC" ] || { echo "ERROR: cannot find yosys simcells.v"; exit 2; }
  for top in sage_ic_top sage_ic_core; do
    yosys -q -p "read_verilog -sv rtl/*.v; synth -flatten -top $top; opt_clean -purge; write_verilog -noattr build/gl/${top}_netlist.v" \
      > build/log/synth_$top.log 2>&1
  done
  iverilog -g2012 -o build/gl/tb_top_gl build/gl/sage_ic_top_netlist.v "$SIMC" tb/tb_sage_ic_top.v 2>/dev/null
  run "tb_sage_ic_top (gate level)" top_gl vvp -n build/gl/tb_top_gl
  iverilog -g2012 -o build/gl/tb_regress_gl build/gl/sage_ic_core_netlist.v "$SIMC" tb/tb_sage_ic_regress.v 2>/dev/null
  run "tb_sage_ic_regress (gate level)" regress_gl vvp -n build/gl/tb_regress_gl +VEC=build/vec
fi

echo
if [ $FAILS -eq 0 ]; then echo "ALL TESTS PASSED"; else echo "$FAILS TEST(S) FAILED"; exit 1; fi
