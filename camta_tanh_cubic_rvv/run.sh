#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PWD/install/verilator/bin:$PATH"
python3 camta_tanh_cubic_rvv/check_model.py
mkdir -p apps/camta_tanh_cubic
cp camta_tanh_cubic_rvv/main.c apps/camta_tanh_cubic/main.c
python3 camta_tanh_cubic_rvv/set_config.py enable
trap 'python3 camta_tanh_cubic_rvv/set_config.py restore' EXIT
make -C apps -B bin/camta_tanh_cubic > camta_cubic_app_build.log 2>&1 || { tail -60 camta_cubic_app_build.log; exit 1; }
make -C hardware verilate > camta_cubic_hw_build.log 2>&1 || { tail -60 camta_cubic_hw_build.log; exit 1; }
set +e
make -C hardware simv app=camta_tanh_cubic > camta_cubic_sim.log 2>&1
rc=$?
set -e
grep -E 'Core Test|tohost|%Error|FAILED|SUCCESS' camta_cubic_sim.log | tail -15 || true
echo "Simulation exit code: $rc"
if [ "$rc" != 0 ]; then echo 'FAIL: use mismatch_index to identify the first mismatch'; exit "$rc"; fi
echo 'PASS: CAMTA and fully vectorized RVV matched bit-exact Q9.15 model, VL 16/64/128/256'
