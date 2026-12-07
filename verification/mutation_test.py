#!/usr/bin/env python3
"""
Mutation test: proves the regression bench can actually FAIL.

Each mutation injects one realistic bug into a temporary copy of rtl/, runs
tb_sage_ic_regress on the quick vector set, and expects FAIL. A mutation that
still passes means the bench is blind to that class of bug.

Run from the project root after ./scripts/simulate.sh has generated build/vec:
    python3 verification/mutation_test.py
"""
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))

MUTATIONS = [
    ("final pixel lost (score read before last count)", "zone_accumulator.v",
     "end else if (done_q) begin\n                    score_q",
     "end else if (frame_ok) begin\n                    score_q"),
    ("zone equations swapped (spec typo)", "pixel_interface.v",
     "assign pix_zone = { (cy >= YHALF), (cx >= XHALF) };",
     "assign pix_zone = { (cx >= XHALF), (cy >= YHALF) };"),
    ("score uses 256*D instead of 255*D", "zone_accumulator.v",
     "= {cnt_q, 8'd0} - {8'd0, cnt_q};", "= {cnt_q, 8'd0};"),
    ("rule B uses >= instead of >", "colour_segmenter.v",
     "assign rule_b_hit = (r > B_TR)", "assign rule_b_hit = (r >= B_TR)"),
    ("rule B 8-bit overflow", "colour_segmenter.v",
     "wire [8:0] g_plus_delta = {1'b0, g} + {1'b0, B_DELTA_RG};",
     "wire [8:0] g_plus_delta = {1'b0, g + B_DELTA_RG};"),
    ("invalid frame does not reset streak", "sage_controller.v",
     "end else if (frame_invalid) begin\n                        streak_q <= {SW{1'b0}};",
     "end else if (frame_invalid) begin\n                        streak_q <= streak_q;"),
    ("medium pulse one cycle short", "pulse_generator.v",
     "localparam [CW-1:0] MED_LEN  = MED_32[CW-1:0];",
     "localparam [CW-1:0] MED_LEN  = MED_32[CW-1:0] - 1'b1;"),
    ("EOL never checked", "pixel_interface.v",
     "wire marks_ok = (in_eol == exp_eol) && (in_eof == exp_eof);",
     "wire marks_ok = (in_eof == exp_eof);"),
    ("rule not frozen per frame", "sage_ic_core.v",
     "wire rule_active = pix_first ? rule_sel_s : rule_frame_q;",
     "wire rule_active = rule_sel_s;"),
    ("fault does not reset controller", "sage_ic_core.v",
     ".run_enable    (run_enable),\n        .scores_valid",
     ".run_enable    (1'b1),\n        .scores_valid"),
    ("EOF error codes swapped", "pixel_interface.v",
     "wire [2:0] mark_err = ( in_eof && !exp_eof) ? ERR_EOF_EARLY   :\n"
     "                          (!in_eof &&  exp_eof) ? ERR_EOF_MISSING :",
     "wire [2:0] mark_err = ( in_eof && !exp_eof) ? ERR_EOF_MISSING :\n"
     "                          (!in_eof &&  exp_eof) ? ERR_EOF_EARLY :"),
    ("controller fires on 2nd frame (CONFIRM off by one)", "sage_controller.v",
     "wire          fire       = qualify && (streak_inc >= CONF) &&",
     "wire          fire       = qualify && (streak_inc >= CONF - 1'b1) &&"),
]


def main():
    vec = os.path.join(ROOT, "build", "vec")
    if not os.path.exists(os.path.join(vec, "expect.hex")):
        sys.exit("run ./scripts/simulate.sh first (needs build/vec)")
    caught = 0
    with tempfile.TemporaryDirectory() as tmp:
        for name, fname, old, new in MUTATIONS:
            rtl = os.path.join(tmp, "rtl")
            shutil.rmtree(rtl, ignore_errors=True)
            shutil.copytree(os.path.join(ROOT, "rtl"), rtl)
            path = os.path.join(rtl, fname)
            src = open(path).read()
            if src.count(old) != 1:
                print(f"SKIP    {name}: pattern not found (RTL changed?)")
                continue
            open(path, "w").write(src.replace(old, new))
            srcs = sorted(os.path.join(rtl, f) for f in os.listdir(rtl))
            sim = os.path.join(tmp, "sim")
            subprocess.run(["iverilog", "-g2012", "-o", sim] + srcs +
                           [os.path.join(ROOT, "tb", "tb_sage_ic_regress.v")],
                           check=True, capture_output=True)
            out = subprocess.run(["vvp", "-n", sim, f"+VEC={vec}"],
                                 capture_output=True, text=True).stdout
            ok = "FAIL" in out
            caught += ok
            first = next((ln.strip() for ln in out.splitlines() if "ERROR" in ln), "")
            print(f"{'CAUGHT ' if ok else 'MISSED!'} {name:52s} {first[:60]}")
    print(f"\n{caught}/{len(MUTATIONS)} mutations caught")
    sys.exit(0 if caught == len(MUTATIONS) else 1)


if __name__ == "__main__":
    main()
