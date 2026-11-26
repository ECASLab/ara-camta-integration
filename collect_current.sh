#!/usr/bin/env bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
OUT=ara_camta_stage3d3f_current_sources.tar.gz
items=(Bender.yml hardware/include/ara_pkg.sv hardware/src/ara.sv hardware/src/ara_sequencer.sv hardware/src/ara_dispatcher.sv hardware/src/cva6_accel_first_pass_decoder.sv hardware/src/lane/lane.sv hardware/src/lane/lane_sequencer.sv hardware/src/lane/operand_queues_stage.sv hardware/src/lane/operand_requester.sv hardware/src/lane/vector_fus_stage.sv hardware/src/lane/camta)
for f in "${items[@]}"; do [[ -e "$f" ]] || { echo "Missing: $f" >&2; exit 1; }; done
# Ignore WSL Zone.Identifier metadata and generated outputs.
tar --exclude='*:Zone.Identifier' -czf "$OUT" "${items[@]}"
echo "Created: $OUT ($(du -h "$OUT" | cut -f1))"
