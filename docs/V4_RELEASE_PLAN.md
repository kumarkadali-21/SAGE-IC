# SAGE-IC V4 release plan and acceptance record

## Release intent
V4 turns the existing geometry parameters into an explicitly supported,
preflight-validated and regression-tested geometry contract. It adds a non-default
32x16 integration test that drives the real pixel-interface, colour segmenter,
and zone accumulator modules and checks per-zone counts and normalized scores.
The original 128x128 configuration remains the default.

## Supported geometry contract
- Width and height are each at least 2 and even.
- Four zones are equal quadrants.
- Pixels per quadrant `(IMG_W/2)*(IMG_H/2)` must be a power of two. The score
  datapath performs division by this area using a binary shift; arbitrary areas
  are not silently accepted as supported.
- Coordinate and counter widths remain derived from geometry in the top-level
  functional design.

Run the host-side preflight:

```bash
python3 verification/geometry_contract.py --width 128 --height 128
python3 verification/geometry_contract.py --width 32 --height 16
```

## Added V4 evidence
- `tb/tb_parameterized_geometry.v`: non-default rectangular frame regression.
- `verification/geometry_contract.py`: parameter preflight.
- `verification/test_geometry_contract.py`: accepted/rejected geometry tests.
- `.github/workflows/ci.yml`: automated Python, lint, RTL regression and mutation
  test workflow.

## Acceptance criteria
- Python geometry unit tests pass.
- Parameterized 32x16 bench passes with counts 128/64/0/32 and scores 255/127/0/63.
- Existing quick regression and lint pass.
- Mutation suite reports all injected faults detected.
- A full Sky130A/LibreLane run is recorded separately; it is not implied by RTL CI.

## Status
Source-level V4 additions are prepared. Local HDL tools were not available in the
execution environment and package-manager network access timed out; HDL simulation,
lint, synthesis, mutation test and physical flow remain **not independently run**
until executed in a tool-equipped environment. Do not label this release as
verified or tapeout-ready before recording those results.
