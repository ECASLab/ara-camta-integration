# Experimental matched RVV baseline for CAMTA/Alveo profiles

Run from `~/MScThesis/ara-camta`:

```bash
bash verification/camta_alveo_rvv/run.sh
```

This installs one new application (`apps/camta_alveo_rvv/main.c`) and one
standalone verification runner; it does **not** change existing benchmarks or RTL.

The application executes CAMTA.CFG, then times CAMTA and an ordinary RVV vector
path for five original Alveo profiles (GELU, tanh, sigmoid, Swish, exp) at
VL=16/64/128/256. Both paths cover vector configuration, input load, compute,
output store, and a memory fence. CAMTA.CFG executes outside the timer.
The RVV path does vectorized per-element region selection, polynomial Horner
stages, Q5.11/Q9.15 conversion and negative-domain symmetry reconstruction.

**Validity gate:** Each architecture executes a smoke test comparing **all 2320
RVV outputs with CAMTA outputs element by element**. If any element differs,
the runner fails before extracting cycle timings, printing the first failing
function/vector-length/index. Such failure is a reason to debug the RVV
reference, **not evidence that CAMTA RTL is wrong**. The comparison does not
replace a separate mathematical accuracy test.

This is a *general RVV baseline*, not a hand-specialized fastest possible
vector program for each function. It uses the Horner datapath for all regions,
including identity-like and constant regions; compilation and architecture
pipeline overheads should be discussed when interpreting speedup.

Additional limitation: the RVV stage-2 and stage-3 arithmetic uses 32-bit
vector multiply and then shifts. If intermediate products exceed signed 32-bit
range, this does not match CAMTA's wider intermediate MAC product. The smoke
output check detects practical discrepancies for the measured data, but is not
proof of equivalence for all Q5.11 inputs. If it fails, use e64 widening
operations for the affected stages; don't weaken the correctness check.

The runner forces independent Verilator builds for arch_0 and arch_1, verifies
the Bender architecture define, and restores pristine C sources even on failure.
Measurements and logs: `verification/camta_alveo_rvv/results/`.
