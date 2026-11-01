#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PWD/install/verilator/bin:$PATH"
python3 camta_exp_rvv_benchmark/check_model.py
mkdir -p apps/camta_exp_rvv
BACKUP="$(mktemp)"
EXISTED=0
if [[ -f apps/camta_exp_rvv/main.c ]]; then cp apps/camta_exp_rvv/main.c "$BACKUP"; EXISTED=1; fi
cleanup() {
  python3 camta_exp_rvv_benchmark/set_config.py restore || true
  if [[ "$EXISTED" == 1 ]]; then cp "$BACKUP" apps/camta_exp_rvv/main.c; else rm -f apps/camta_exp_rvv/main.c; fi
  rm -f "$BACKUP"
  echo 'Restored the original application source and simulation harness.'
}
trap cleanup EXIT
cp camta_exp_rvv_benchmark/main.c apps/camta_exp_rvv/main.c
python3 camta_exp_rvv_benchmark/set_config.py enable
make -C apps -B bin/camta_exp_rvv > camta_exp_app_build.log 2>&1 || { tail -60 camta_exp_app_build.log; exit 1; }
make -C hardware verilate > camta_exp_hw_build.log 2>&1 || { tail -60 camta_exp_hw_build.log; exit 1; }
set +e
make -C hardware simv app=camta_exp_rvv > camta_exp_sim.log 2>&1
rc=$?
set -e
grep -E 'Core Test|tohost|%Error|FAILED|SUCCESS' camta_exp_sim.log | tail -15 || true
echo "Simulation exit code: $rc"
if [[ "$rc" != 0 ]]; then exit "$rc"; fi
echo 'PASS: exp RVV matches CAMTA/reference, VL=16,64,128,256'
