#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 camta_horner_verification/set_test_config.py square
mkdir -p apps/camta_square
cp camta_horner_verification/main.c apps/camta_square/main.c
make -C apps -B bin/camta_square > camta_square_app_build.log 2>&1
make -C hardware verilate > camta_square_rtl_build.log 2>&1
set +e
make -C hardware simv app=camta_square > camta_square_sim.log 2>&1
rc=$?
set -e
printf 'CAMTA square simulation exit code: %d\n' "$rc"
grep -E 'Core Test|SUCCESS|FAILED|tohost|Error' camta_square_sim.log | tail -25 || true
if (( rc != 0 )); then
    echo 'FAIL: inspect camta_square_sim.log; do not interpret tohost alone as a numeric mismatch.'
    exit "$rc"
fi
echo 'PASS: square-mode CAMTA application completed (16,64,128,16 elements).'
