# New ideas

## Already built into v2.0

1. **Both colour rules on the chip, chosen with one pin (`rule_sel`).** The pin is sampled
   at each frame start, so you can switch rules live during a demo and every frame is still
   classified with exactly one rule. This also satisfies "keep the rule configurable"
   without merging the two candidates.
2. **Video-standard stream flags (SOF / EOL / EOF on the pixel itself).** This is the same
   convention as AXI4-Stream video (`tuser` = SOF, `tlast` = EOL), so an FPGA or MCU bridge
   can drive it directly. It is also what makes "too many pixels" and "malformed lines"
   detectable, and lets the chip resynchronise on the next SOF after a truncated frame.
3. **Industrial-style e-stop.** Latched, with a rising-edge reset (`fault_clear`). This is
   the behaviour ISO 13850 expects from a machine e-stop. Releasing the button never
   restarts anything by itself.
4. **Pulse widths that scale to real valves.** `MEDIUM_CYCLES` / `HIGH_CYCLES` can be set to
   millions of clocks (e.g. 2,500,000 = 100 ms) without overflow. Overlapping events extend
   the spray rather than being dropped, which turns sustained detection into continuous
   spraying. Build a "demo" variant with ~0.5 s pulses and an LED on each output so the
   result can be seen without a scope.
5. **Sustained vs one-shot spraying (`ONE_SHOT`).** Sustained suits a moving boom.
   One-shot suits a static camera over one plant (no repeated dosing).
6. **Image bridge + RTL on real pictures.** `tools/image_to_stream.py` turns a photo or a
   webcam frame into the exact pin stream, prints what the chip should do, writes a
   damage-mask preview, and lets you run the RTL regression bench on that picture.
7. **Functional vs physical top.** All debug signals for simulation, 42 pins for silicon.

## Worth doing next

1. **Byte-serial pixel input (fits Tiny Tapeout or Caravel).** 24 RGB pins dominate the pin
   count. Sending R, G, B on 8 pins over 3 clocks gives 49,152 clocks per frame
   (about 2 ms at 25 MHz, still around 500 fps). The pins become 8 data inputs, 8 control
   inputs (valid, SOF, EOL, EOF, abort, e-stop, external fault, fault clear; `rule_sel`
   becomes a parameter) and 7 outputs. That matches the Tiny Tapeout pin budget (8 in /
   8 out / 8 bidirectional plus dedicated clock and reset, on Sky130), the cheapest real
   route to silicon for a student project. The area probably needs a multi-tile slot.
   Caravel's 38 user GPIOs would also fit. The rest of the design is unchanged: add a
   3-byte deserialiser in front of `pixel_interface`. An RGB565 option (2 clocks per pixel)
   is a middle ground.
2. **Score read-back port.** One serial output that shifts the four 8-bit scores after
   each `frame_done` (32 clocks). With it the laptop bridge can display per-zone scores live
   from the chip, using a single extra pin.
3. **Green-guarded yellow/brown rule (candidate C).** Rule A plus `G <= R`. It keeps the
   detection of yellowing and browning and removes the sunlit-leaf false positives. Calibrate
   it on a labelled dataset (PlantVillage has tomato/potato leaf images) and report
   precision/recall per rule. That table is what turns "heuristic" into "measured heuristic".
4. **Vegetation mask first, then damage.** Precision agriculture commonly uses the
   Excess-Green index ExG = 2G − R − B to separate plants from soil. Counting damage only
   among plant pixels would remove most soil false positives. It is two adders and a
   comparator, so it still needs no line buffers.
5. **Dose proportional to score.** Replace the two fixed widths with
   `width = k × (score − 100)` for scores ≥ 100. That is a proportional dose rather than
   two steps, using one multiplier-free shift-and-add.
6. **Hysteresis on exit.** Today one NORMAL frame stops a sustained zone. Requiring 2 NORMAL
   frames to stop would remove flicker at the 100 boundary.
7. **Runtime configuration over SPI.** Thresholds, rule constants, `CONFIRM_FRAMES` and pulse
   widths are synthesis parameters now. A small SPI register bank (4 pins) would make them
   adjustable in the field and remove the need for `rule_sel`.
8. **Formal checks.** SymbiYosys properties such as "spray_out is 0 whenever
   emergency_stop is 1", "at most one event per zone per frame" and "a pulse is exactly 5
   or 10 cycles when not re-triggered" would prove the safety claims for all input
   sequences, not just the simulated ones.
