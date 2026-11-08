#!/usr/bin/env bash
set -euo pipefail
verilator --binary --timing --assert -Wno-fatal --top-module tb_camta_cfg_gather \
  --Mdir /tmp/camta_cfg_gather_obj \
  hardware/src/lane/camta/camta_cfg_gather.sv \
  hardware/src/lane/camta/camta_shared_config.sv \
  verification/camta_cfg/tb_camta_cfg_gather.sv
/tmp/camta_cfg_gather_obj/Vtb_camta_cfg_gather
