# SAGE-IC v2.0 — Architecture

Smart Agricultural Guidance and Evaluation IC. Educational prototype: colour heuristic,
not a validated disease classifier; digital spray requests, not a certified valve driver.

## Frozen requirements (unchanged)

RGB888 · 128 × 128 (16,384 px) · 4 zones of 64 × 64 (4,096 px) · 25 MHz single clock ·
Sky130A / sky130_fd_sc_hd · Verilog · LibreLane · external camera/bridge supplies the pixel stream.

## Block diagram

```
 pins ──► pixel_interface ──► colour_segmenter ──► zone_accumulator ──► sage_controller ──► pulse_generator ──► AND ──► spray_out[3:0]
          (input regs,         (rule A | rule B,     (4 × 13-bit counts,   (severity, 3-frame   (exact 5/10 clk,     ▲
           SOF/EOL/EOF          rule_sel frozen       score at frame end,   confirmation,        re-trigger policy)   │ safety_ok
           checks, x/y, zone)   per frame)            reject bad frames)    events)                                   │ (combinational)
                                                                                 ▲ run_enable                         │
 emergency_stop, external_fault, fault_clear ──────────────────────────► fault_manager ───────────────────────────────┘
 rst_n ──► reset_sync (async assert, sync release) ──► every block
```

| Module | Responsibility | Never does |
|---|---|---|
| `reset_sync` | async-assert / sync-release reset | — |
| `sync_2ff` | 2-flop synchroniser for slow async inputs | — |
| `pixel_interface` | input registers, raster position, SOF/EOL/EOF/abort/stray checks, zone of each pixel, frame ok / reject + code | colour classification |
| `colour_segmenter` | combinational per-pixel rule A or B | counting, state |
| `zone_accumulator` | 4 independent counters, frame-boundary clear, score at frame end, frame-result pipeline | spray decisions |
| `sage_controller` | severity, per-zone confirmation streaks, one-cycle events | drive outputs |
| `pulse_generator` | 4 exact pulse timers, re-trigger policy, output gate | decide severity |
| `fault_manager` | latched e-stop / external fault, `safety_ok`, `run_enable` | — |
| `sage_ic_core` | integration, functional view with debug ports | duplicate submodule logic |
| `sage_ic_top` | physical view, 42 pins | — |

## Pipeline and latency

| Edge / cycle (final pixel on pins = *t*) | What happens |
|---|---|
| edge *t*+1 | pixel captured in the input register (pins → one flop, easy I/O timing) |
| cycle *t*+1 | protocol check + colour rule + zone decode (combinational) |
| edge *t*+2 | pixel counted into its zone; `frame_ok` registered as `done_q` |
| edge *t*+3 | scores computed **from the count registers**; `frame_done` high in cycle *t*+3 |
| edge *t*+4 | controller event (one cycle) |
| edge *t*+5 | pulse timer loaded; `spray_out` high from cycle *t*+5 |

### Why the final pixel can never be lost

v1.0 needed a "next-count" trick because it computed scores on the same edge that counted
the last pixel. v2.0 waits one cycle: at edge *t*+2 the last pixel is counted, at *t*+3 the
score logic reads the registers, which now include it. If the next frame's first pixel is
counted at *t*+3 (zero-gap frames), the score logic still sees the pre-edge register values.
Tests: "ONLY the final pixel damaged", "ONLY the first pixel damaged", "zero-gap frame B".

## Score unit (one unit, end to end)

The controller consumes **only** the 8-bit normalised score:

```
score = floor(255 × D / 4096)   = ((D << 8) − D) >> 12      (no multiplier)
```

| Threshold | Score | Equivalent raw count D |
|---|---|---|
| MEDIUM | ≥ 100 | ≥ 1607 (39.2 % of the zone) |
| HIGH | ≥ 180 | ≥ 2892 (70.6 % of the zone) |

The Python model uses the identical integer formula; the accumulator bench checks every
D = 0…4096 in every zone.

## Severity and confirmation

| Score | Severity | Pulse |
|---|---|---|
| 0–99 | NORMAL | none |
| 100–179 | MEDIUM | 5 clocks = 200 ns |
| 180–255 | HIGH | 10 clocks = 400 ns |

**Policy A** (spec §9 option A): a zone qualifies on any non-NORMAL frame; after
`CONFIRM_FRAMES = 3` consecutive qualifying *valid* frames it fires with the **latest**
frame's severity. Chosen over option B because a zone whose score hovers around 180
(MEDIUM/HIGH alternating through noise) would never be sprayed under B.

Streaks are per zone and reset by: a NORMAL frame for that zone; any rejected frame (all
zones); any fault (all zones). Nothing changes while no frame finishes (stalls).

**Re-trigger mode** (`ONE_SHOT` parameter):

* `0` (default, sustained): after confirmation, each further qualifying frame produces one
  event. A damaged area that stays in view keeps being treated — what a moving sprayer needs.
* `1`: fire once, then stay silent until the zone reports a NORMAL frame (v1.0 behaviour).

Events only occur on a `scores_valid` cycle, so a held condition can never re-trigger every clock.

## Pulse generator

Exact widths (`MEDIUM_CYCLES`, `HIGH_CYCLES` parameters, counter width derived from the
larger). A new event on a busy channel reloads `max(remaining, requested)`: the new event
gets its full duration, a MEDIUM event never shortens a running HIGH pulse, and nothing is
silently dropped (`dbg_pulse_merged` shows it). At the default 5/10 clocks this cannot happen
(frames are ≥ 16,384 clocks apart); it matters when pulses are scaled to valve times.

## Safety

`spray_out[i] = pulse_active[i] AND safety_ok`, where
`safety_ok = rst_n_sync & ~fault_latched & ~emergency_stop & ~external_fault` (raw pins,
combinational: no clock needed to cut the outputs). The state machines use the synchronised
`run_enable` instead, so the asynchronous pins never reach a flop's D input directly. Fault
behaviour is **latched**; recovery needs a `fault_clear` rising edge with both inputs low,
then three fresh frames. Protocol errors are not safety faults (see interface contract).

## Resource estimate (Yosys generic synthesis of `sage_ic_top`)

184 flip-flops (all with async reset, no latches) and about 1,150 simple gates. Debug-only
registers (count snapshots, 52 flops) are removed in the physical top.

## Parameters

| Parameter | Default | Where |
|---|---|---|
| `A_Y_R_MIN, A_Y_G_MIN, A_Y_B_MAX, A_BR_R_MIN, A_BR_G_MAX` | 150, 120, 130, 70, 170 | rule A |
| `B_TR, B_DELTA_RG` | 120, 24 | rule B |
| `MEDIUM_THRESHOLD, HIGH_THRESHOLD` | 100, 180 | controller |
| `CONFIRM_FRAMES` | 3 | controller |
| `ONE_SHOT` | 0 | controller |
| `MEDIUM_CYCLES, HIGH_CYCLES` | 5, 10 | pulse generator — e.g. 2,500,000 / 5,000,000 for 100 ms / 200 ms valve pulses |

If you change a parameter, change the same constant in `verification/sage_model.py`.
