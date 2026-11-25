#!/usr/bin/env bash
set -euo pipefail
ROOT="${1:-$PWD}"
cd "$ROOT"
for p in hardware/src/ara_dispatcher.sv hardware/src/lane/lane.sv hardware/src/lane/lane_sequencer.sv hardware/src/ara.sv; do
  test -f "$p" || { echo "ERROR missing $p"; exit 2; }
done
printf '\n== Experimental instruction guard ==\n'
grep -n -A8 -B2 "6'b111110:" hardware/src/ara_dispatcher.sv || true
printf '\n== CAMTA bridge configuration ==\n'
grep -n -A2 'config_committed_i' hardware/src/lane/lane.sv || true
printf '\n== Shared config instantiation ==\n'
grep -n 'camta_shared_config' hardware/src/ara.sv hardware/src/lane/lane.sv || true
printf '\n== CAMTA command acceptance and command register ==\n'
grep -n 'camta_cmd_ready_i\|vfu_operation_valid_o <=\|cmd_valid_i(vfu_operation' hardware/src/lane/{lane_sequencer,lane}.sv || true
printf '\n== Verilator build ==\n'
make -C hardware verilate > camta_final_build.log 2>&1 || { tail -60 camta_final_build.log; exit 1; }
echo 'PASS: Verilator build (not functional CAMTA proof)'
