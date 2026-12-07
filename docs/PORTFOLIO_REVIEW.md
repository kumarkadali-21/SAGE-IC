# Portfolio and resume review

## What this demonstrates today

- RTL architecture and module decomposition.
- Pixel-stream protocol checking and malformed-frame recovery.
- Fixed-point/count-based image scoring and quadrant datapaths.
- Sequential temporal policy, pulse generation and safety inhibit logic.
- Self-checking HDL benches, Python reference-model thinking and mutation testing.
- Exposure to open-source synthesis and a Sky130A/LibreLane setup.

## Resume-worthiness

**Yes, it is resume-worthy as a substantial academic RTL/design-verification project**, especially when you can explain the interface contract, score arithmetic, state machines, safety behavior and verification strategy in a technical interview.

It is not yet evidence of an ASIC tapeout, silicon validation, production image processing, or professional signoff. Do not describe it as fabricated, tapeout-ready, field-validated, or disease-detection AI.

## Before public GitHub / resume finalization

1. Run CI locally or on GitHub and retain successful logs.
2. Independently rerun the complete testbench and mutation suite.
3. Run Yosys and inspect area/cell statistics; record exact configuration and tool version.
4. Run LibreLane/Sky130A and publish only reviewed metrics: die/core area, cell area, timing/slack, routing status, DRC/LVS status and warnings. Avoid claiming signoff if any required checks are incomplete.
5. Produce a clean architecture figure and a short demo waveform/terminal recording.
6. Verify contributor names/permissions and choose a license with all authors.
7. Add an actual measurement-backed results table to README.

## Suggested resume bullet (after test gates)

**SAGE-IC | Verilog RTL & Design Verification** — Developed a modular four-zone RGB-stream processing RTL prototype with frame-protocol validation, selectable colour heuristics, normalized severity scoring, temporal confirmation and latched fault interlock; built self-checking testbenches, a Python reference model and automated regression/mutation checks; configured an open-source Sky130A physical-design flow.

Add physical-design numbers only after a successful, reproducible run.
