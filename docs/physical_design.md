# LibreLane / Sky130A physical design notes

## Files

| File | Purpose |
|---|---|
| `physical/config.yaml` | LibreLane design config (same layout as LibreLane's own `spm` example) |
| `physical/constraints.sdc` | timing constraints, used for both PnR and signoff STA |
| `physical/pin_order.cfg` | pin sides; plain `#N/#S/#E/#W` markers + pin regexes, **no comments** (the parser has no comment syntax) |
| `scripts/run_librelane.sh` | runs lint, then `librelane physical/config.yaml` (add `--dockerized` if you use Docker) |

Variable names were checked against the LibreLane 3.0.17 source: `IO_PIN_ORDER_CFG`
(replaces `FP_PIN_ORDER_CFG`), `PL_TARGET_DENSITY_PCT` (percent; the old
`PL_TARGET_DENSITY` fraction is a deprecated alias), `PNR_SDC_FILE`, `SIGNOFF_SDC_FILE`,
`FP_CORE_UTIL`. **This package has not been run through LibreLane here** (no PDK or
OpenROAD in the build environment). Expect to tune `FP_CORE_UTIL` after the first run.

## Size estimate

Generic Yosys synthesis of `sage_ic_top`: 184 flip-flops and about 1,150 simple gates. In
sky130_fd_sc_hd that is roughly 10,000–15,000 µm² of cells. At 40 % utilisation the core is
around 0.03–0.04 mm² (≈ 180–200 µm square). Read the real figure from the synthesis report
and adjust.

## Timing

One clock at 40 ns. Every stream input goes straight into a flop. The longest internal path
is input register → colour comparators → zone counter increment (≈ 13-bit add), far below
40 ns in sky130. The asynchronous inputs only drive synchronisers, except the 2–3 gate
safety path to `spray_out`, which is timed as an input-to-output path. `rst_n` is a false
path because its release goes through `reset_sync`. The I/O delays (20 % of the period) are
placeholders until the camera-bridge and board timing are known.

## Pins

42 signal pins (35 in, 7 out). This core-only macro is not a packaged chip. A tape-out still
needs a pad ring, ESD and a package, or a harness such as Caravel or Tiny Tapeout. Neither
fits 42 pins as-is; see `docs/new_ideas.md` (byte-serial input) for how to get to 15–22 pins.

## Remaining open items (unchanged from v1.0)

Pad ring, ESD, package, power integrity, multi-corner STA, DRC/LVS/antenna signoff and
shuttle rules. See `tapeout_checklist.md`.
