# Changelog

## 4.0.0 — Portfolio release candidate

- Explicitly documented supported raster geometry constraints and score-arithmetic assumption.
- Added host-side geometry preflight and unit tests for valid/invalid configurations.
- Added non-default 32×16 rectangular RTL integration regression with per-quadrant count and score assertions.
- Added CI workflow for geometry checks, lint, RTL regression and mutation testing.
- Reworked README for architecture, reproducibility, limitations and honest validation status.
- **Release gate:** HDL test/lint/synthesis/mutation and physical-design evidence must be rerun and recorded before calling V4 verified/final.

## 2.0.0 — Supplied baseline

See original design history and issue analysis in `docs/v1_bug_report.md` and the prior `docs/verification_report.md`.
