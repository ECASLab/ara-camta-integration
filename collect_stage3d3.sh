#!/usr/bin/env bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
out="${1:-ara_camta_stage3d3_current_sources.tar.gz}"
files=(
 Bender.yml
 hardware/include/ara_pkg.sv
 hardware/src/ara_sequencer.sv
 hardware/src/ara_dispatcher.sv
 hardware/src/cva6_accel_first_pass_decoder.sv
 hardware/src/lane/lane.sv
 hardware/src/lane/lane_sequencer.sv
 hardware/src/lane/operand_queue.sv
 hardware/src/lane/operand_queues_stage.sv
 hardware/src/lane/operand_requester.sv
 hardware/src/lane/vector_fus_stage.sv
 hardware/src/lane/vector_regfile.sv
)
for f in "${files[@]}"; do [[ -f "$f" ]] || { echo "Missing: $f" >&2; exit 1; }; done
report="$(mktemp)"
trap 'rm -f "$report"' EXIT
{
 echo '=== revision ==='; git rev-parse HEAD
 echo '=== status ==='; git status --short
 echo '=== changed files ==='; git diff --name-only
 echo '=== CAMTA issue and completion references ==='
 rg -n 'VFU_Camta|CamtaA|camta_issue|camta_done|InsnQueueDepth|vinsn_done' hardware/include/ara_pkg.sv hardware/src/ara_sequencer.sv hardware/src/lane/{lane,lane_sequencer,operand_requester,operand_queues_stage,vector_fus_stage}.sv || true
} > "$report"
mkdir -p .stage3d3_snapshot
cp "$report" .stage3d3_snapshot/report.txt
[[ -d hardware/src/lane/camta ]] || { echo 'CAMTA RTL folder missing' >&2; exit 1; }
tar czf "$out" "${files[@]}" hardware/src/lane/camta .stage3d3_snapshot/report.txt
rm -rf .stage3d3_snapshot
echo "Created $out"
