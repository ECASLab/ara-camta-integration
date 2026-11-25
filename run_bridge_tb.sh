#!/usr/bin/env bash
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
RTL="$HERE/../ara_camta_stage3d3e_issue_bridge"
if [[ ! -f "$RTL/camta_issue_bridge.sv" ]]; then
  RTL="hardware/src/lane/camta"
fi
for f in camta_issue_bridge.sv camta_issue_metadata.sv; do
  [[ -f "$RTL/$f" ]] || { echo "Missing $RTL/$f" >&2; exit 1; }
done
if command -v iverilog >/dev/null; then
  out=$(mktemp); trap 'rm -f "$out"' EXIT
  iverilog -g2012 -s tb_camta_bridge -o "$out" "$RTL/camta_issue_metadata.sv" "$RTL/camta_issue_bridge.sv" "$HERE/tb_camta_bridge.sv"
  vvp "$out"
elif command -v verilator >/dev/null; then
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  verilator --binary --timing --assert -Wno-fatal --top-module tb_camta_bridge --Mdir "$tmp" "$RTL/camta_issue_metadata.sv" "$RTL/camta_issue_bridge.sv" "$HERE/tb_camta_bridge.sv" > "$tmp/build.log" 2>&1 || { tail -60 "$tmp/build.log"; exit 1; }
  "$tmp/Vtb_camta_bridge"
else
  echo 'Neither iverilog nor verilator found in PATH' >&2; exit 1
fi
