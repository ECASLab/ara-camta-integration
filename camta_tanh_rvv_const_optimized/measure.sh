#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
APP=apps/camta_tanh_cubic/main.c
OPT=camta_tanh_rvv_const_optimized/main.c
if [[ ! -f "$OPT" ]]; then echo "Missing $OPT" >&2; exit 1; fi
mkdir -p apps/camta_tanh_cubic
BACKUP="$(mktemp)"
EXISTED=0
if [[ -f "$APP" ]]; then cp "$APP" "$BACKUP"; EXISTED=1; fi
cleanup() {
  if [[ "$EXISTED" == 1 ]]; then cp "$BACKUP" "$APP"; else rm -f "$APP"; fi
  rm -f "$BACKUP"
  make -C apps -B bin/camta_tanh_cubic > camta_opt_restore_build.log 2>&1 || echo 'WARNING: restored source but ELF rebuild failed (see camta_opt_restore_build.log)' >&2
  echo 'Restored pre-optimization application source.'
}
trap cleanup EXIT
cp "$OPT" "$APP"
python3 camta_tanh_rvv_const_optimized/extract_cycles.py
