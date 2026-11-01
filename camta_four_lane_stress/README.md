# Four-lane CAMTA VFU stress test

Install this folder at the root of `~/MScThesis/ara-camta` and run:

```bash
bash camta_four_lane_stress/run_four_lane.sh
```

The test instantiates **four real `camta_vfu` modules from the working repository**, applies independent writeback-grant stalls to each lane, checks 12 input/output words per lane (192 SEW16 elements total), verifies metadata and completion occur exclusively on granted final writebacks, and requires different lane-completion cycles. It uses CAMTA CONST mode to simplify bit-exact output checking; this tests writeback integrity under stalls, not Horner arithmetic (already checked by the square-mode application).

## Boundary

This is a **four-lane VFU boundary test**, NOT an Ara test. It does **not** instantiate `ara_sequencer.sv`, `operand_requester.sv`, or `ara_testharness.sv`; thus it cannot validate global instruction-retirement accounting or Ara VRF arbitration under pressure. A further Ara-level assertion/injection test is required before claiming those are stress verified.

Verilator warnings may be written to `camta_four_lane_stress/build.log`. Report any build failure with `tail -60 camta_four_lane_stress/build.log`.
