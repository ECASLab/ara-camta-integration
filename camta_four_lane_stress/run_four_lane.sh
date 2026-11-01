#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
V="${VERILATOR:-$ROOT/install/verilator/bin/verilator}"
if [[ ! -x "$V" ]]; then V="$(command -v verilator || true)"; fi
if [[ -z "$V" ]]; then echo 'ERROR: Verilator not found' >&2; exit 1; fi
RTL="$ROOT/hardware/src/lane/camta"
"$V" --binary --timing --assert -Wall -Wno-fatal \
  -Wno-BLKSEQ -Wno-SYNCASYNCNET -Wno-PROCASSINIT \
  --top-module tb_camta_four_lane \
  --Mdir "$ROOT/camta_four_lane_stress/obj_four_lane" \
  "$ROOT/camta_four_lane_stress/tb_camta_four_lane.sv" \
  "$RTL/camta_vfu.sv" "$RTL/camta_lane64_buffered.sv" \
  "$RTL/camta_lane64_adapter.sv" "$RTL/camta_stream_adapter.sv" \
  "$RTL/camta_unit_core.v" "$RTL/camta_horner_seq.v" \
  "$RTL/camta_region_select.v" "$RTL/camta_mode_bypass.v" \
  "$RTL/camta_symmetry_pre.v" "$RTL/camta_symmetry_post.v" \
  > "$ROOT/camta_four_lane_stress/build.log" 2>&1
"$ROOT/camta_four_lane_stress/obj_four_lane/Vtb_camta_four_lane"
