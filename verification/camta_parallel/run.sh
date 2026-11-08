#!/usr/bin/env bash
set -euo pipefail
ROOT="$(git rev-parse --show-toplevel)"
RTL="$ROOT/hardware/src/lane/camta"
if [[ -x "$ROOT/install/verilator/bin/verilator" ]]; then
  VERILATOR="$ROOT/install/verilator/bin/verilator"
else
  VERILATOR="$(command -v verilator)"
fi
BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT
"$VERILATOR" --binary --timing --assert -Wno-fatal \
  --top-module tb_camta_parallel --Mdir "$BUILD" \
  "$RTL/camta_symmetry_pre.v" \
  "$RTL/camta_region_select.v" \
  "$RTL/camta_mode_bypass.v" \
  "$RTL/camta_horner_seq.v" \
  "$RTL/camta_symmetry_post.v" \
  "$RTL/camta_unit_core.v" \
  "$RTL/camta_stream_adapter.sv" \
  "$RTL/camta_lane64_adapter.sv" \
  "$RTL/camta_lane64_buffered.sv" \
  "$RTL/camta_lane64_parallel.sv" \
  "$RTL/camta_vfu.sv" \
  "$ROOT/verification/camta_parallel/tb_camta_parallel.sv" \
  >"$BUILD/build.log" 2>&1 || { tail -80 "$BUILD/build.log"; false; }
"$BUILD/Vtb_camta_parallel"
