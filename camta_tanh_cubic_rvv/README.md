# CAMTA vs fully vectorized RVV: non-linear `tanh` profile

This benchmark uses the previously documented **MQLeNet-5 CAMTA tanh configuration**, not the *thesis table's fitted H/H/H degree 3/3/2* configuration. Its region modes are **HORNER/HORNER/CONST**, degrees **3/3/0**, thresholds **1.25/3.5**, symmetry **ODD**. All coefficients are in signed Q5.11, as follows (a3,a2,a1,a0):

* r0: (-76,-552,2202,-10)
* r1: (54,-476,1416,614)
* r2: (0,0,0,2046)

This is a **genuinely nonlinear cubic function benchmark**. It is much closer to the intended CAMTA workload than the previous provisional degree-1 experiment, but should not be presented as the final fitted thesis experiment until the exact thesis H/H/H coefficients are available.

## Run

From `~/MScThesis/ara-camta`, extract package, then:

```bash
bash camta_tanh_cubic_rvv/run.sh
```

`run.sh` performs an exhaustive independent numeric/range proof on [-4,+4], installs the bare-metal app in `apps/camta_tanh_cubic`, temporarily configures the simulation harness, builds and runs. The harness is restored automatically. No `printf` is used. If the result reports a nonzero tohost, look at `tanh_mismatch_index` to isolate the failing sample; the exit code 1–4 identifies the failing VL.

**Only after the functional PASS**, extract cycles using:

```bash
python3 camta_tanh_cubic_rvv/extract_cycles.py
```

This script temporarily enables the **same fitted parameters** for every measurement, rebuilds the simulator, and restores the source and harness afterward. It takes 8 simulated measurements and reports cycles and speedup.

Both timed blocks include load, compute, output store and fence. These are application-visible cycles; the benchmark does not separately measure first output writeback, configuration programming, or forced stalls. Relative to the previous *linear* profile, the RVV baseline must now perform three polynomial stages. A vectorized H/H/CONST implementation is used, with r2 evaluated as a cubic having zero higher-order coefficients. This last choice is correct but adds unnecessary RVV arithmetic in the constant region; a specialized RVV baseline may perform better and should be studied before final claims.

## Arithmetic conditions

For this profile and the constrained [-4,+4] domain, the independent exhaustive `check_model.py` verifies every intermediate CAMTA 24-bit Q9.15 accumulator and RVV 32-bit multiplication fits without overflow. The vector baseline uses 32-bit multiplication and does not implement arbitrary 24-bit overflow or rounding for other profiles.
