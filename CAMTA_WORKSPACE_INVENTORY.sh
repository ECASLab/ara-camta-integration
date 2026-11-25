#!/usr/bin/env bash
set -euo pipefail
cd "${1:-$HOME/MScThesis/ara-camta}"
if [[ ! -f Bender.yml || ! -d hardware || ! -d apps ]]; then
  echo 'ERROR: Argument is not the Ara repository root.' >&2; exit 2
fi
mkdir -p checkpoints
stamp="$(date +%Y%m%d_%H%M%S)"
report="checkpoints/camta_workspace_inventory_${stamp}.txt"
{
  echo "CAMTA/Ara workspace inventory, $stamp"
  echo "Repository: $PWD"
  echo
  echo '=== GIT ==='
  git branch --show-current || true
  git rev-parse HEAD || true
  git status --short --untracked-files=normal || true
  echo
  echo '=== Root folders (candidate historical packages; DO NOT DELETE blindly) ==='
  find . -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort
  echo
  echo '=== Root ZIP/TAR and benchmark scripts ==='
  find . -mindepth 1 -maxdepth 1 -type f \( -name '*.zip' -o -name '*.tar.gz' -o -name '*camta*.py' -o -name '*.patch' \) -printf '%f\n' | sort
  echo
  echo '=== Current CAMTA RTL files ==='
  find hardware/src/lane/camta -type f -printf '%p\n' | sort
  echo
  echo '=== CAMTA apps ==='
  find apps -maxdepth 2 -type d -iname '*camta*' -print | sort
  echo
  echo '=== Special Windows metadata files ==='
  find hardware/src config hardware/include hardware/tb -type f -name '*:Zone.Identifier' -print 2>/dev/null || true
  echo
  echo '=== Tool defines ==='
  grep -n 'CAMTA_ENABLE_EXPERIMENTAL' hardware/build/verilator/bender_script_default 2>/dev/null || true
  echo
  echo '=== Log files at root ==='
  find . -mindepth 1 -maxdepth 1 -type f -name '*.log' -printf '%f\n' | sort
} > "$report"
echo "Inventory saved: $report"
echo "No files moved or deleted. No git changes made."
if [[ "${2:-}" == '--snapshot' ]]; then
  snapshot="checkpoints/camta_working_snapshot_${stamp}.tar.gz"
  paths=(Bender.yml hardware/Makefile hardware/src hardware/include hardware/tb config)
  for optional in apps/camta_identity apps/camta_square apps/camta_tanh_rvv apps/camta_exp_rvv; do
    [[ -e "$optional" ]] && paths+=("$optional")
  done
  tar -czf "$snapshot" "${paths[@]}"
  echo "Working source snapshot saved: $snapshot"
  echo 'NOTE: This snapshot does NOT automatically include arbitrary extra app/benchmark folders or toolchain dependencies.'
fi
