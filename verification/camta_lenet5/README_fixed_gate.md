# MQLeNet-5 Q6.10 gate (software only)

All files added under `apps/camta_lenet5_fixed/` and `verification/camta_lenet5/`.
No RTL, hardware Makefiles, existing RVV benchmarks, or original `camta_evaluation` are modified.

From root:
```
python3 verification/camta_lenet5/run_fixed_gate.py --samples 10
```
Host-only first. If 10/10 passes and you intend to spend simulation time, run:
```
python3 verification/camta_lenet5/run_fixed_gate.py --samples 1 --simulate
```
The runner assumes Ara's `apps/Makefile` can build `bin/camta_lenet5_fixed` by source auto-discovery. If compilation fails, inspect `fixed_ara_build.log`; do not change RTL.

**Scope:** This matches the host fixed-point approximation used in previous `host_fixed_port`, not a bit-exact stage-by-stage comparison to the original Xilinx `ap_fixed` library. No CAMTA custom instruction is invoked yet. The layer output and 10000-image accuracy tests are subsequent steps.
