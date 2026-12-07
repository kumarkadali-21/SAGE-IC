# What was wrong in v1.0 (and how v2.0 fixes it)

Every v1.0 testbench printed PASS, but the tests were too shallow to see these problems.
The ones marked **reproduced** were demonstrated by simulating the original v1.0 RTL.

## Functional bugs

| # | Problem in v1.0 | Evidence | Fix in v2.0 |
|---|---|---|---|
| 1 | **Too-many-pixel frames accepted as valid.** A 16,385-pixel frame completed at pixel 16,384, was scored and counted as a confirmation frame; the extra pixel only raised an error afterwards. Spec §7 requires rejection. | reproduced: 3 of 3 frames accepted | `frame_end` (EOF) flag checked on pixel (127,127): missing EOF → `EOF_MISSING`, frame rejected |
| 2 | **No line-boundary checking at all.** Spec §7 requires malformed lines to be rejected; v1.0 had no line signal, so a frame of 127- and 129-pixel rows was accepted. | code review | `line_end` (EOL) checked on every row → `EOL_BAD` |
| 3 | **A source using the common "SOF on the first pixel" convention never completed a frame, silently.** The first pixel was dropped, every frame ended one pixel short, and `fault_active` even read 0 at the end. | reproduced: 0 of 3 frames completed | SOF is defined *with* pixel (0,0) (AXI4-Stream-video style), unambiguous and documented |
| 4 | **One truncated frame cost two frames.** A `frame_start` during a frame aborted it but did not start the new one, so the following good frame was also discarded. | code review | SOF during a frame rejects the old frame **and** starts the new one (resync) |
| 5 | **Persistent damage sprayed only once.** After firing, a zone disarmed until it reported a clean frame: a damaged strip that stays in view (moving sprayer) got one 400 ns pulse. | reproduced: 6 HIGH frames → 1 pulse | Default *sustained* mode: one pulse per qualifying frame after confirmation. v1.0 behaviour kept as `ONE_SHOT = 1` |
| 6 | **`CONFIRM_FRAMES` > 4 never fired** (hard-coded 2-bit counters). | reproduced: CONFIRM_FRAMES=5, 12 frames → 0 pulses | counter width = `$clog2(CONFIRM_FRAMES+1)` |
| 7 | **Pulses longer than 15 clocks were wrong** (4-bit counters): HIGH_CYCLES = 20 gave a 4-clock pulse. Real valve times are impossible. | reproduced: 20 requested → 4 measured | counter width derived from the longest pulse; tested at 300 / 1000 clocks |
| 8 | **Colour rule matched neither specified candidate.** It used `>=` instead of `>` and added an unspecified blue term (`R ≥ B + 16`), which spec §5 forbids ("must not be silently combined"). | code review | Candidates A and B implemented exactly as written, selected by `rule_sel` |
| 9 | **Any protocol error acted as an emergency stop**, cutting a pulse confirmed from earlier valid frames, while the bad frame itself could still have been counted (bug 1). | reproduced in bug 1 run: oversize frame fired, then pulse suppressed | protocol errors reject the frame and reset streaks; safety faults are separate |
| 10 | **No `external_fault` input**, although spec §11 requires it. | port list | added |
| 11 | **E-stop behaviour undefined** (spec §11: "do not silently choose"): released e-stop resumed immediately. | reproduced | latched fault + rising-edge `fault_clear`, documented |
| 12 | **Asynchronous e-stop drove synchronous logic directly** (metastability risk in controller and pulse generator). | code review | 2-flop synchronisers for the state path; raw input only on the combinational output gate |
| 13 | **Reset release not synchronised** (spec §12 requires it). | code review | `reset_sync` (async assert, sync release) |
| 14 | `zone_accumulator` decided "frame complete" on its own (x = y = 127) instead of using the protocol checker, so any future protocol check would have been bypassed. | code review | accumulator only produces scores on the interface's `frame_ok` |
| 15 | Spray outputs were driven through a counter decode → possible glitches on a pin that drives external hardware. | code review | output = registered `active` flop AND safety gate |

## Physical-flow bugs

| # | Problem | Fix |
|---|---|---|
| 16 | `pin_order.cfg` was all `#` comment lines, but LibreLane's pin-order parser has **no comment syntax**: `#` starts a side marker (`# E…` would even be parsed as side *East*). The IO placement step would abort. | real pin order file, verified with LibreLane's own parser |
| 17 | `PL_TARGET_DENSITY: 0.45` uses the deprecated fractional name (auto-converted, but obsolete). | `PL_TARGET_DENSITY_PCT: 50` |
| 18 | SDC constrained ports that would not exist on a sensible physical top and missed others (`frame_complete`, counts …). | SDC written against the 42-pin `sage_ic_top` |
| 19 | 84 debug output pins on the "physical" top (4 scores + 4 counts). | functional view (`sage_ic_core`) vs physical view (`sage_ic_top`) split, as spec §14 asks |

## Test-quality issues

* `tb_pixel_interface` never checked `frame_complete` (the check was an empty `if` body).
* `tb_colour_segmenter` had 4 vectors and no threshold boundaries.
* No top-level testbench, no Python ↔ RTL comparison, no test of a single fault path.

## Inconsistency found in the specification itself

Spec §4 gives `zone_id[1] = (x >= 64)`, `zone_id[0] = (y >= 64)`, but its own table puts
**Zone 1 at top-right** and **Zone 2 at bottom-left**. Those equations would make top-right
= `10` = Zone 2. v2.0 follows the table (`zone = {y >= 64, x >= 64}`); the Python model and
a mutation test lock this in. The spec text should be corrected.

## Lint

v1.0: 9 Verilator `-Wall` warnings (width truncation/expansion, unused signals, blocking
assignment in sequential logic). v2.0: zero.
