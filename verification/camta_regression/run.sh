#!/usr/bin/env bash
set -euo pipefail

ROOT="$(git rev-parse --show-toplevel)"
SUITE="$ROOT/verification/camta_regression"
RTL="$ROOT/hardware/src/lane/camta"

if [[ -x "$ROOT/install/verilator/bin/verilator" ]]; then
  VERILATOR="$ROOT/install/verilator/bin/verilator"
else
  VERILATOR="$(command -v verilator)"
fi

run_test() {
  local top="$1"

  echo "=== RUNNING $top ==="

  "$VERILATOR" --binary --timing --assert -Wall -Wno-fatal \
    --top-module "$top" \
    --Mdir "$SUITE/obj_$top" \
    "$SUITE/tb/$top.sv" \
    "$RTL/camta_stream_adapter.sv" \
    "$RTL/camta_shared_config.sv" \
    "$RTL"/camta_*.v \
    > "$SUITE/${top}_build.log" 2>&1 || {
      tail -60 "$SUITE/${top}_build.log"
      exit 1
    }

  "$SUITE/obj_$top/V$top"
}

cd "$SUITE"

python3 tools/generate_vectors.py --output tb/vectors.txt

run_test tb_camta_stress
run_test tb_camta_numerical
run_test tb_camta_config

echo "PASS: All CAMTA regressions against authoritative RTL"
