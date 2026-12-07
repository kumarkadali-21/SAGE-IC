# SAGE-IC v2.0 — Interface Contract

All stream inputs are synchronous to `clk` (25 MHz, 40 ns). The source must meet
setup/hold at the chip pins (the SDC budgets 20 % of the period for board + source delay).

## 1. Pixel stream protocol

Side-band flags are qualified by `pixel_valid`: they are only looked at on a cycle where
`pixel_valid = 1`, and they describe **the pixel on that same cycle**.

| Flag | Asserted on | Meaning |
|---|---|---|
| `frame_start` (SOF) | pixel (0,0) | first pixel of a frame |
| `line_end` (EOL) | pixel (127, y) for every row | last pixel of a row |
| `frame_end` (EOF) | pixel (127,127) | last pixel of the frame (carries EOL **and** EOF) |
| `frame_abort` | any cycle, `pixel_valid` not required | abandon the current frame; a pixel in the same cycle is discarded |
| `pixel_valid = 0` | — | stall; nothing advances, coordinates hold |

Raster order: x = 0…127 left→right, y = 0…127 top→bottom. Coordinates advance only on accepted pixels.

```
clk          _/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_   ...   _/‾\_/‾\_/‾\_
pixel_valid  ___/‾‾‾‾‾‾‾‾‾‾‾\___/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾   ...   ‾‾‾‾‾‾‾‾‾\____
frame_start  ___/‾‾‾\_____________________________   ...   ______________
line_end     _____________________________________   ...   ____/‾‾‾\_____   (x = 127)
frame_end    _____________________________________   ...   ____/‾‾‾\_____   (127,127)
rgb_data     ===<0,0><1,0><2,0>===<3,0><4,0>=======   ...   <126,127><127,127>
                               ^ stall: pixel_valid low, coordinates hold
```

Back-to-back frames with **zero** idle cycles between EOF and the next SOF are supported.

### Frame acceptance

A frame is accepted (scores produced, `frame_done` pulse) only if every one of its
16,384 pixels carries exactly the expected SOF/EOL/EOF flags and no abort occurs.
Otherwise the frame is rejected with one `frame_invalid` pulse and an error code; the rest
of that frame is swallowed silently until the next SOF.

| Code | Name | Cause | Detects |
|---|---|---|---|
| 1 | ABORT | `frame_abort` while a frame is active | aborted frame |
| 2 | SOF_EARLY | SOF while a frame is active | truncated frame / illegal overlap — the **new** frame is started (resync) |
| 3 | EOL_BAD | EOL missing at x = 127, or present at x < 127 | malformed line boundaries |
| 4 | EOF_EARLY | EOF before pixel (127,127) | too few pixels |
| 5 | EOF_MISSING | pixel (127,127) without EOF | too many pixels |
| 6 | STRAY | pixel without SOF while no frame is active | stray data, stream already running at reset |

A rejected frame never produces scores and **resets every zone's confirmation streak**.
It does not cut a spray pulse that was already confirmed by earlier valid frames.

## 2. Physical interface — `sage_ic_top` (42 signal pins)

| Pin | Dir | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | 25 MHz clock |
| `rst_n` | in | 1 | active-low reset; asynchronous assert, synchronised release (2 clocks) |
| `rgb_data` | in | 24 | `{R[23:16], G[15:8], B[7:0]}`, unsigned |
| `pixel_valid` | in | 1 | pixel present this cycle |
| `frame_start` | in | 1 | SOF, with pixel (0,0) |
| `line_end` | in | 1 | EOL, with pixel (127,y) |
| `frame_end` | in | 1 | EOF, with pixel (127,127) |
| `frame_abort` | in | 1 | abandon the current frame |
| `rule_sel` | in | 1 | colour rule: 0 = candidate A (yellow/brown), 1 = candidate B (red-dominant, recommended). Synchronised; sampled at each SOF, so a frame is never classified with two rules |
| `emergency_stop` | in | 1 | active high, asynchronous. Immediate output cut + latched fault |
| `external_fault` | in | 1 | active high, asynchronous. Same behaviour as `emergency_stop` |
| `fault_clear` | in | 1 | rising edge clears a latched fault once both fault inputs are low |
| `spray_out` | out | 4 | one digital spray request per zone (0 = top-left … 3 = bottom-right) |
| `frame_done` | out | 1 | 1-cycle pulse: a valid frame was scored |
| `protocol_error` | out | 1 | sticky: the most recent frame result was a rejection (cleared by the next valid frame) |
| `fault_active` | out | 1 | outputs are currently inhibited (reset, e-stop, external fault, or latched fault) |

35 inputs + 7 outputs = 42 signal pins plus power. Scores and counts are deliberately **not**
pins (v1.0 exposed 84 debug outputs).

## 3. Functional (simulation) interface — `sage_ic_core`

Same pins as above plus debug outputs, used by the testbenches:

| Port | Width | Description |
|---|---|---|
| `dbg_scores_valid` | 1 | = `frame_done` |
| `dbg_frame_invalid` | 1 | 1-cycle pulse per rejected frame |
| `dbg_err_code` | 3 | cause of the last rejection (table above) |
| `dbg_scores` | 32 | `{score3, score2, score1, score0}`, 8-bit normalised |
| `dbg_counts` | 52 | `{count3 … count0}`, 13-bit raw damage counts |
| `dbg_severity` | 8 | 2 bits per zone: 00 NORMAL, 01 MEDIUM, 10 HIGH |
| `dbg_streak` | 8 | consecutive qualifying frames per zone (saturates at 3) |
| `dbg_armed` | 4 | zone may fire (only changes in ONE_SHOT mode) |
| `dbg_evt_start`, `dbg_evt_high` | 4+4 | controller → pulse generator events |
| `dbg_pulse_busy`, `dbg_pulse_merged` | 4+4 | pulse state before the safety gate; re-trigger indicator |
| `dbg_fault_latched`, `dbg_run_enable` | 1+1 | safety state |
| `dbg_frame_active`, `dbg_rule_active` | 1+1 | protocol / colour-rule state |

## 4. Timing

| Event | Clock (final pixel on the pins = cycle *t*) |
|---|---|
| input register captures the pixel | edge *t*+1 |
| pixel counted, frame accepted | edge *t*+2 |
| `frame_done` / scores valid | cycle *t*+3 |
| controller event | cycle *t*+4 |
| `spray_out` high | cycles *t*+5 … *t*+9 (MEDIUM) or *t*+14 (HIGH) |
| `emergency_stop` → `spray_out` low | combinational, no clock edge |

## 5. Safety behaviour (latched, chosen explicitly)

1. `emergency_stop` or `external_fault` high → `spray_out` forced to 0 through a combinational gate.
2. Two clocks later the synchronised input sets `fault_latched`: every confirmation streak and every running pulse is cleared.
3. Releasing the input does **not** resume anything (`fault_active` stays 1).
4. Recovery = rising edge on `fault_clear` while both fault inputs are low (or a reset). A stuck-high `fault_clear` cannot auto-recover.
5. After recovery three fresh valid frames are needed before any zone sprays. Nothing pending resumes.
6. Image processing continues during a fault (frames are still checked and scored), so diagnostics stay alive.

Limitation: a fault pulse shorter than ~2 clock periods (80 ns) blanks the outputs for its
duration but may not be latched by the synchroniser. Real e-stop circuits are debounced to
milliseconds; hold the input at least 2 clocks.

## 6. Electrical boundary

These are logical RTL ports, not pad cells. Voltage levels, drive strength, ESD, pad ring and
package are outside this RTL.
