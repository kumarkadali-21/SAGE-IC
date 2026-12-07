#!/usr/bin/env bash
# Harden sage_ic_top with LibreLane (Classic flow, sky130A / sky130_fd_sc_hd).
#
#   Nix devshell (recommended by LibreLane):   ./scripts/run_librelane.sh
#   Docker:                                    ./scripts/run_librelane.sh --dockerized
#
# Extra arguments are passed straight to librelane (e.g. --pdk-root <dir>).
# Results appear in physical/runs/<timestamp>/ (final GDS in .../final/gds).
set -euo pipefail
cd "$(dirname "$0")/.."
command -v librelane >/dev/null || {
  echo "ERROR: 'librelane' not found. Enter the LibreLane nix-shell, or pip install librelane and use --dockerized."
  exit 2
}
librelane --version || true
./scripts/lint.sh
exec librelane "$@" physical/config.yaml
