#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PWD/install/verilator/bin:$PATH"
python3 camta_tanh_rvv_const_optimized/check_model.py
python3 camta_tanh_rvv_const_optimized/check_optimization.py
mkdir -p apps/camta_tanh_cubic
BACKUP="$(mktemp)"
EXISTED=0
if [[ -f apps/camta_tanh_cubic/main.c ]]; then cp apps/camta_tanh_cubic/main.c "$BACKUP"; EXISTED=1; fi
cleanup() {
  python3 camta_tanh_rvv_const_optimized/set_config.py restore || true
  if [[ "$EXISTED" == 1 ]]; then cp "$BACKUP" apps/camta_tanh_cubic/main.c; else rm -f apps/camta_tanh_cubic/main.c; fi
  rm -f "$BACKUP"
  echo 'Restored the original application source and simulation harness.'
}
trap cleanup EXIT
cp camta_tanh_rvv_const_optimized/main.c apps/camta_tanh_cubic/main.c
python3 camta_tanh_rvv_const_optimized/set_config.py enable
make -C apps -B bin/camta_tanh_cubic > camta_opt_app_build.log 2>&1 || { tail -60 camta_opt_app_build.log; exit 1; }
make -C hardware verilate > camta_opt_hw_build.log 2>&1 || { tail -60 camta_opt_hw_build.log; exit 1; }
set +e
make -C hardware simv app=camta_tanh_cubic > camta_opt_sim.log 2>&1
rc=$?
set -e
grep -E 'Core Test|tohost|%Error|FAILED|SUCCESS' camta_opt_sim.log | tail -15 || true
echo "Simulation exit code: $rc"
if [[ "$rc" != 0 ]]; then exit "$rc"; fi
echo 'PASS: optimized RVV constant-region selection matches CAMTA/reference, VL=16,64,128,256'
