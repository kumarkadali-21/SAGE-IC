<p align="center">
  <img src="sage-ic-banner.png.png" alt="SAGE-IC Project Banner" width="100%">
</p>
<p align="center">
  <img src="https://img.shields.io/badge/RTL-Verilog-8A2BE2?style=for-the-badge&logo=amd&logoColor=white">
  <img src="https://img.shields.io/badge/PDK-Sky130A-blue?style=for-the-badge">
  <img src="https://img.shields.io/badge/Physical%20Design-LibreLane-green?style=for-the-badge">
  <img src="https://img.shields.io/badge/Verification-Self--Checking-orange?style=for-the-badge">
  <img src="https://img.shields.io/badge/Version-V4-brightgreen?style=for-the-badge">
</p>
# SAGE-IC — Smart Agricultural Guidance & Evaluation IC

**A configurable, four-zone RGB-stream processing RTL prototype for selective agricultural intervention.**

SAGE-IC ingests a synchronous RGB888 raster, classifies pixels using a selectable colour heuristic, accumulates per-quadrant damage-like pixel counts, normalizes severity, confirms persistence across valid frames, and emits four independent spray-request signals behind a latched safety interlock.

> **Research/learning prototype only.** The colour rules are heuristics, not validated plant-disease detection. Outputs are digital requests, not certified actuator controls. No field efficacy, safety certification, tapeout, or production readiness is claimed.

## Highlights

- Modular Verilog RTL: stream protocol checker, segmentation, four-zone accumulator, temporal controller, pulse generator, fault manager and synchronizers.
- RGB888 stream with explicit SOF/EOL/EOF and frame-abort semantics.
- Two separately specified colour rules selectable at the interface.
- Normalized 8-bit quadrant score and MEDIUM/HIGH severity policy.
- Consecutive-valid-frame confirmation and configurable pulse lengths.
- Latched emergency/external fault handling.
- Python bit-level reference model, vector generators, self-checking benches and mutation testing.
- Sky130A / LibreLane configuration included; physical-flow completion is tracked separately from RTL validation.
- **V4:** formalized supported geometry contract and a non-default rectangular 32×16 regression to exercise parameterized raster dimensions.

## Architecture

<p align="center">
  <img src="sage-ic-architecture.png.png" alt="SAGE-IC RTL Architecture" width="100%">
</p>

See [`docs/architecture.md`](docs/architecture.md), [`docs/interface_contract.md`](docs/interface_contract.md), and [`docs/physical_design.md`](docs/physical_design.md).
## Physical Design Results
## Physical Design Gallery

### Final Layout — Sky130A

<p align="center">
  <img src="docs/images/sage-ic-final-layout.png.png" alt="SAGE-IC final physical layout" width="100%">
</p>

<p align="center">
  <em>Final KLayout-rendered design from the LibreLane implementation flow.</em>
</p>

**Target:** Sky130A · LibreLane · 25 MHz (40 ns clock)

SAGE-IC was taken through the configured RTL-to-GDS physical-design flow. The following metrics are from the reported run `RUN_2026-12-07_07-08-27`.

| Metric | Reported Result |
|---|---:|
| Standard-cell area | 13,780.7 µm² |
| Core area | 25,036.5 µm² |
| Die area | 30,708.4 µm² |
| Routed wirelength | 22,872 µm |
| Clock period | 40 ns |
| Worst setup slack | +20.693 ns |
| Setup violations | 0 |
| Hold violations | 0 |
| DRC violations | 0 reported |
| Antenna violations | 0 reported |

### Flow

RTL → Synthesis → Floorplanning → Placement → CTS → Routing → Timing Analysis → GDS

### Implementation Notes

- Physical implementation was completed using the Sky130A platform and LibreLane.
- The reported run produced final GDS and DEF views.
- Zero reported DRC errors does not establish foundry signoff or manufacturing readiness.
- Two floating nets and 446 lint warnings remain review items.
- IR-drop analysis is not signoff-quality because the required source-location configuration was unavailable.
- Timing and physical metrics are tool-run results and should be independently reviewed before being used as production claims.


## Repository map

| Path | Purpose |
|---|---|
| `rtl/` | Synthesizable design modules |
| `tb/` | Self-checking unit and system benches, including V4 geometry test |
| `verification/` | Python reference model, vector generators, mutation and geometry-contract checks |
| `tools/` | Image-to-stream utility and sample image |
| `physical/` | Sky130A / LibreLane config, SDC and pin-order inputs |
| `scripts/` | Lint, simulation and physical-flow launch scripts |
| `docs/` | Design rationale, interface, verification and release notes |
| `.github/workflows/ci.yml` | Automated CI workflow |

## Quick start (Ubuntu / WSL)

Install tools (Debian/Ubuntu):

```bash
sudo apt-get update
sudo apt-get install -y iverilog verilator yosys python3 python3-pil
```

Run checks from repository root:

```bash
python3 -m unittest discover -s verification -p 'test_*.py' -v
python3 verification/geometry_contract.py --width 128 --height 128
python3 verification/geometry_contract.py --width 32 --height 16
./scripts/lint.sh
./scripts/simulate.sh
python3 verification/mutation_test.py
```

Optional extended regression and generic gate-level checks (requires Yosys):

```bash
./scripts/simulate.sh --full --gate
```

Image conversion utility (Pillow required; camera mode additionally requires OpenCV):

```bash
python3 tools/image_to_stream.py tools/sample_leaf.png --rule B --out build/img
```

Physical design (LibreLane and a configured Sky130A environment required):

```bash
./scripts/run_librelane.sh
```

Physical flow must be run and reviewed independently; included config files do not establish completed place-and-route or signoff.

## Geometry contract (V4)

- Default remains **128×128**.
- Width and height must be even and at least 2 so four equal quadrants exist.
- `(IMG_W/2) × (IMG_H/2)` must be a power of two. The current score arithmetic uses shift-based division; arbitrary quadrant areas are not represented as supported configurations.
- V4 adds a real non-default **32×16** stream-level regression. It expects quadrant damage counts `128 / 64 / 0 / 32` and scores `255 / 127 / 0 / 63`.

Run `verification/geometry_contract.py` before selecting another parameter set. See [`docs/V4_RELEASE_PLAN.md`](docs/V4_RELEASE_PLAN.md).

## Verification status

The project archive received for this release contained a prior verification report claiming passing unit/system/generic-gate tests and 12/12 mutation detections. These are **reported baseline results**, not independently reproduced by this packaging pass. The V4 test and CI workflow are newly added and must run in a tool-equipped environment before claiming V4 verified.

| Check | Status in this preparation environment |
|---|---|
| Source and structure audit | Completed |
| Python geometry tests | Run before release packaging; record output |
| Icarus regression | Not run here (Icarus unavailable; package mirror timed out) |
| Verilator lint / Yosys synthesis | Not run here (tools unavailable) |
| Mutation suite | Not independently rerun |
| LibreLane / Sky130A | Not run for V4 |
| Tapeout/signoff | Not claimed |

## Known limitations / next research steps

1. Colour thresholds are heuristic and require agronomic data, calibrated imaging and evaluation before making disease claims.
2. Camera sensor timing, memory/buffering, external host interface and deployment integration are not a complete production camera subsystem.
3. Pulse outputs need a separately designed, rated, isolated and certified actuator stage for any real equipment.
4. Complete reproducible Sky130A physical implementation, inspect timing/area/power reports, and resolve warnings before making ASIC-flow claims.
5. Confirm project authorship/credits and select a repository license with all contributors before public release.

## Credits and license

Preserve and credit all contributors listed in the original project report and obtain their agreement before public release. No license is added in this prepared tree because authorship/ownership and contributor permissions must be confirmed; absent a license, GitHub's default copyright applies.

## Resume-ready summary (accurate after tests are reproduced)

**SAGE-IC — Parameterized 4-Zone RGB Stream Processing RTL**: Designed a modular Verilog pipeline for protocol-checked RGB pixel classification, quadrant-level score accumulation, temporal confirmation, pulse generation and latched safety interlocks; developed self-checking verification, a Python reference model and a Sky130A/LibreLane physical-design setup.

Only include measured area, timing, power, test counts or “completed physical design” after the corresponding reports exist and have been reviewed.
