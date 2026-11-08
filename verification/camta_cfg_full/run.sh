#!/usr/bin/env bash
set -euo pipefail
export PATH="$PWD/install/verilator/bin:$PATH"
LOG_DIR=/tmp/camta_cfg_full_logs
mkdir -p "$LOG_DIR"
# Existing configuration/gather checks and both CAMTA datapaths.
bash verification/camta_cfg/run.sh > "$LOG_DIR/gather.log" 2>&1
bash verification/camta_regression/run.sh > "$LOG_DIR/core.log" 2>&1
bash verification/camta_bridge/run.sh > "$LOG_DIR/bridge.log" 2>&1
bash verification/camta_parallel/run.sh > "$LOG_DIR/parallel.log" 2>&1
make -C apps -B bin/camta_cfg_switch > "$LOG_DIR/app.log" 2>&1
for PARALLEL in 0 1; do
    make -C hardware verilate camta_parallel=$PARALLEL > "$LOG_DIR/ara_${PARALLEL}_build.log" 2>&1
    make -C hardware simv app=camta_cfg_switch > "$LOG_DIR/ara_${PARALLEL}_sim.log" 2>&1
    grep -q 'SUCCESS.*tohost = 0' "$LOG_DIR/ara_${PARALLEL}_sim.log"
    echo "PASS: software CAMTA.CFG switching, camta_parallel=$PARALLEL"
done
printf 'PASS: all CAMTA.CFG integration regressions\n'
