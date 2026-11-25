# CAMTA final characterization (no RTL modifications)

From `~/MScThesis/ara-camta`:

```bash
bash verification/camta_characterization/finalize.sh
```

This script operates on the existing `apps/camta_characterization/main.c` from the Phase 1/2 characterization package. It **temporarily instruments** that source and rebuilds the application to extract actual Q5.11 results through Ara's `tohost` ABI, then restores the original file in a `finally` block. It also rebuilds the normal ELF on exit. No other source files are edited by this script; the existing `measure.sh` wrappers temporarily change their own benchmark application source and harness as they already did, and restore them.

Tasks:

1. For **both** architecture variants, extract 16 actual `tanh` outputs and 16 actual `exp` outputs, compare them bit-exactly across A/B, and calculate MAE, RMSE and maximum absolute error against Python `math.tanh` and `math.exp` for the existing Q5.11 input vector. No invented accuracy pass thresholds: inspect the measured errors and domain coverage first. The high-precision reference is not the same thing as the CAMTA polynomial specification. Note: this small vector is a smoke-test accuracy dataset, not a full function-domain sweep.
2. Measure software-visible configuration sequence (`rdcycle` before `vsetivli`, `vle64.v` and `CAMTA.CFG`; `rdcycle` after `CAMTA.CFG`). **Includes** the vector register setup and configuration load in the instruction sequence; it is *not* an isolated controller stage-to-ack figure, nor an isolated external-memory latency measurement.
3. Repeat the `exp` benchmark on each architectural variant twice by default, recording RVV VL=16 observations. Any disagreement is **reported as unresolved**, not silently averaged away.

Output: `verification/camta_characterization/results/final_characterization.json` plus per-test logs. If the run fails, inspect the `final_*_build.log` and `final_*_sim.log` files in that directory.

Optional faster debug modes: `--skip-exp-repeat`, `--only-architecture 0`, `--exp-repeats 3`.

**Important:** This script deliberately rebuilds many application variants to recover unambiguous individual output values without changing the RTL or simulator. The simulator executable is built once per architectural variant, except that existing benchmark scripts may independently rebuild it. Nothing is committed automatically. The previously reported `tanh`/`exp` benchmark cycles are still **execution-only** measurements; the included configuration sequence is reported separately, not falsely added as though it covered all load/store/fence effects of an end-to-end workload.
