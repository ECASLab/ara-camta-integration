#!/usr/bin/env bash
set -euo pipefail

ROOT="$(git rev-parse --show-toplevel)"
RTL="$ROOT/hardware/src/lane/camta"
TB="$ROOT/verification/camta_bridge/tb_camta_bridge.sv"

if [[ -x "$ROOT/install/verilator/bin/verilator" ]]; then
  VERILATOR="$ROOT/install/verilator/bin/verilator"
else
  VERILATOR="$(command -v verilator)"
fi

BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT

"$VERILATOR" --binary --timing --assert -Wno-fatal \
  --top-module tb_camta_bridge \
  --Mdir "$BUILD_DIR" \
  "$RTL/camta_issue_metadata.sv" \
  "$RTL/camta_issue_bridge.sv" \
  "$TB" \
  > "$BUILD_DIR/build.log" 2>&1 || {
    tail -60 "$BUILD_DIR/build.log"
    exit 1
  }

"$BUILD_DIR/Vtb_camta_bridge"

echo "PASS: CAMTA bridge test against authoritative RTL"
