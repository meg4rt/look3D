#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -f "$work/filament-colors.3mf"; rmdir "$work"' EXIT
python3 Tests/filament_colors.py "$work/filament-colors.3mf"
Scripts/render-smoke.sh --filament-fixture "$work/filament-colors.3mf"
