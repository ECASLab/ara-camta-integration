#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -f hardware/src/ara_sequencer.sv ]]; then echo 'Run from extracted directory inside ara-camta'; exit 1; fi
if ! grep -q 'CAMTA_RETIRE_MONITOR' hardware/src/ara_sequencer.sv; then
  echo 'Apply camta_retirement_monitor.patch before running this script.'; exit 1
fi
if ! grep -q 'CAMTA_ENABLE_EXPERIMENTAL' hardware/Makefile; then
  echo 'CAMTA_ENABLE_EXPERIMENTAL missing in hardware/Makefile; aborting.'; exit 1
fi
cp hardware/Makefile hardware/Makefile.camta_monitor_backup
restore() { mv hardware/Makefile.camta_monitor_backup hardware/Makefile; }
trap restore EXIT
python3 - <<'PY2'
from pathlib import Path
p = Path('hardware/Makefile')
s = p.read_text()
old = '--define CAMTA_ENABLE_EXPERIMENTAL=1'
assert old in s, 'Expected prior CAMTA_ENABLE_EXPERIMENTAL definition'
s = s.replace(old, old + ' --define CAMTA_RETIRE_MONITOR=1', 1)
p.write_text(s)
PY2
# Rebuild source list and RTL with the instrumentation enabled.
make -C hardware verilate > camta_retire_build.log 2>&1 || { tail -65 camta_retire_build.log; exit 1; }
echo 'PASS: Verilator build with retirement assertions'
if [[ ! -f apps/bin/camta_square ]]; then
  echo 'Square application missing. Run camta_horner_verification/run_square.sh once first.'
  exit 1
fi
set +e
make -C hardware simv app=camta_square > camta_retire_sim.log 2>&1
rc=$?
set -e
grep -E 'CAMTA_RETIRE|Core Test|FAILED|SUCCESS|Error' camta_retire_sim.log | tail -65 || true
if (( rc != 0 )); then echo "FAIL: simulation exit $rc"; exit "$rc"; fi
if ! grep -q 'CAMTA_RETIRE: PASS' camta_retire_sim.log; then
  echo 'FAIL: no CAMTA completion observed by sequencer monitor'; exit 1
fi
if ! grep -q 'Core Test .* SUCCESS' camta_retire_sim.log; then
  echo 'FAIL: application did not report SUCCESS'; exit 1
fi
echo 'PASS: Ara-level retirement invariants for exercised CAMTA instructions'
echo 'NOTE: natural workload does not guarantee forced lane stagger or writeback stalls.'
