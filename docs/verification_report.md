# SAGE-IC v2.0 — Verification report

Tools: Icarus Verilog 12.0, Verilator 5.020, Yosys (Ubuntu package), Python 3.
Command: `./scripts/simulate.sh --full --gate` → **ALL TESTS PASSED** (≈ 3 min).

## Reference model

`verification/sage_model.py` was written from the specification, not translated from the
RTL: colour rules, beat-level protocol checker with error codes, zone mapping, the
`floor(255·D/4096)` score, severity, confirmation policy and events.
`verification/gen_vectors.py` turns a scripted + random scenario into a cycle-by-cycle pin
stimulus and the model's expected results.

## Results

| Bench | What it proves | Result |
|---|---|---|
| `tb_colour_segmenter` | 46,250 Python-model vectors (every threshold at T−1/T/T+1, single-channel sweeps, 0/255 extremes, `G+DELTA` overflow region, 20,000 random), then **all 16,777,216 colours × both rules** against an independent reference | PASS |
| `tb_pixel_interface` | reset values; zone, first-pixel and last-pixel flags + next coordinate checked on **every** accepted pixel; stalls; zero-gap frames; too few (EOF early, truncated + resync); too many (EOF missing + extra row); EOL missing/early; abort mid-frame / while idle / coincident with a pixel; stray burst → exactly one error; SOF without valid; malformed first pixel; mid-frame reset | PASS (19 scenarios) |
| `tb_zone_accumulator` | exact counts and scores for clean / full / single-zone frames; boundaries 99/100/101/179/180/181 and 0/1/4095/4096; **only the final pixel damaged**; **only the first pixel damaged**; zero-gap frames; rejected frame leaves scores untouched; stale counts never leak; **score formula for every D = 0…4096 in all four zones** | PASS |
| `tb_sage_controller` | four instances (default, ONE_SHOT, CONFIRM=1, CONFIRM=5); severity boundaries; 1/2/3 frames; sustained vs one-shot; re-arm; policy A with mixed severities (latest wins); invalid frame resets; fault resets and suppresses; stalls; zone independence; events only ever 1 cycle and only after a frame | PASS |
| `tb_pulse_generator` | exactly 5 / 10 clocks on every channel; all four at once; output one clock after start; re-trigger never shortens, extends correctly, seamless on last cycle; run_enable cancels with no resume; safety gate cuts with **no clock edge**; 300 / 1000-clock pulses exact; reset mid-pulse | PASS |
| `tb_fault_manager` | inhibited in reset; immediate combinational cut; latch after synchroniser; clear ignored while pressed; release alone does not resume; rising-edge clear; external fault; stuck-high clear cannot auto-recover; two faults; reset clears | PASS |
| `tb_sage_ic_top` (pins only) | `frame_done` at final pixel + 3, `spray_out` at + 5; widths at the pins; e-stop mid-pulse cut before the next edge; latched; no resume; processing continues in fault; 3 fresh frames after clear; external fault held through a frame; protocol error keeps confirmed pulse but restarts streak; mid-frame reset | PASS |
| `tb_sage_ic_regress` | 628,218 clock cycles, 41 frame results (33 valid, 8 rejected, all six error types), every score / count / error code / event / pulse width / pulse start cycle vs the Python model; stalls, zero-gap frames, both rules, rule pin flipped mid-frame, e-stop and external-fault recovery | PASS (41 results, 28 pulses) |
| gate level | `tb_sage_ic_top` on the synthesized `sage_ic_top` netlist and `tb_sage_ic_regress` on the synthesized `sage_ic_core` netlist (Yosys generic cells) | PASS |
| `image_to_stream.py` | RTL vs model on a real image (sample leaf, both rules) | PASS |

## Mutation test — can the benches fail?

`verification/mutation_test.py` injects 12 realistic bugs, one at a time, and requires the
regression bench to FAIL:

| Injected bug | Caught by |
|---|---|
| final pixel lost (v1.0's original concern) | score mismatch |
| zone equations swapped (as written in spec §4) | score mismatch |
| 256·D instead of 255·D | score mismatch |
| rule B `>=` instead of `>` | score mismatch |
| rule B 8-bit overflow of `G + DELTA` | score mismatch |
| invalid frame does not reset streak | event mismatch |
| MEDIUM pulse one cycle short | pulse width mismatch |
| EOL never checked | valid/rejected mismatch |
| rule not frozen per frame | score mismatch |
| fault does not reset controller | event mismatch |
| EOF_EARLY / EOF_MISSING codes swapped | error code mismatch |
| fires on 2nd frame instead of 3rd | event mismatch |

**12 / 12 caught.**

## Static checks

* Verilator `--lint-only -Wall`: **0 warnings** on both `sage_ic_top` and `sage_ic_core`
  (one intentional, commented waiver: discarded fraction bits of the score product).
* Yosys `synth -flatten` + `check -assert`: 0 problems, **no latches**, no multiple drivers;
  184 flip-flops, all with asynchronous reset.

## Not covered yet

* Sky130 standard-cell synthesis, STA, and the LibreLane run itself (no PDK in the build
  environment); see `physical_design.md`.
* Formal proofs of the safety properties (proposed in `new_ideas.md`).
* Fault pulses shorter than 2 clocks (documented limitation).
* The colour rules' accuracy on real crop images: needs a labelled dataset.
