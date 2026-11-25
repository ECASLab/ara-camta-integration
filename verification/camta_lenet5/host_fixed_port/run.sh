#!/usr/bin/env bash
set -euo pipefail
ROOT="${HOME}/MScThesis/camta_evaluation/examples/lenet5"
SRC="verification/camta_lenet5/host_fixed_port"
mkdir -p "$SRC/build"
g++ -O2 -std=c++17 -Wall -Wextra -Werror "$SRC/main.cpp" -o "$SRC/build/mqlenet_fixed_host"
set +e
"$SRC/build/mqlenet_fixed_host" "$ROOT/model-weights" "$ROOT/model-tests" "${1:-10}" "${2:-}" | tee "$SRC/build/host_run.log"
code=${PIPESTATUS[0]}
set -e
if [[ "$code" -eq 3 ]]; then
 echo 'Classification mismatch: inspect output; this is NOT an Ara2/CAMTA-RTL result.' >&2
 exit 3
fi
exit "$code"
