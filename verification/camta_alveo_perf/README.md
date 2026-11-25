# Alveo profile performance A/B with output-fingerprint comparison

From the repository root: `bash verification/camta_alveo_perf/run.sh`.

Tests the five frozen original Alveo U55C CAMTA profiles (GELU, tanh,
sigmoid, Swish, exp) for VL 16, 64, 128, and 256 on both architectures.
Each hardware variant is **forcibly rebuilt** using `make -B verilate` and its
Bender invocation is checked for the presence/absence of `CAMTA_FOUR_WAY=1`.

The program times `vsetvli`, vector load, VCAMTA, store, and fence;
configuration is outside the measured interval. For every one of the 40
architecture/function/VL combinations, the runner extracts both the cycle
counter and a 32-bit FNV-derived hash of all VL outputs through `tohost`.
The run fails if any A/B output hashes differ. The source is restored in a
`finally` block, including after errors.

Results are in `verification/camta_alveo_perf/results/performance.json` and
`performance.csv`.

**Scope:** A/B hashes check architectural equivalence, not numerical correctness
versus the mathematical reference. The earlier Alveo profiles regression
validated 16 samples per function. A mathematically matched RVV benchmark
is a separate step. This tool does not modify any RTL.
