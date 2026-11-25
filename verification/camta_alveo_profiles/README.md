# Alveo U55C original profiles -> Ara2

The package uses **only** the five original rank-1 MaxAbsErr profiles in `SCALAR_CAMTA_OPT_V4/SW/camta.cpp`.

- GELU [-8,8] / RESIDUAL / 3-3-1
- tanh [-4,4] / ODD / 3-3-2
- sigmoid [-8,8] / COMPLEMENT / 3-3-2
- Swish [-8,8] / RESIDUAL / 3-2-2
- exp [-1,1] / NONE / 3-3-3

All configuration data are signed Q5.11 raw integers. `profiles.json` retains the parameters and `packed_manifest.json` documents the exact 239-bit configuration and test samples.

## Run from repository root

```
tar -xzf camta_alveo_ara2_regression.tar.gz
bash verification/camta_alveo_profiles/run.sh --smoke-only
bash verification/camta_alveo_profiles/run.sh
```

For a faster pilot: `bash verification/camta_alveo_profiles/run.sh --samples 4`.

Requires the previously working experimental CAMTA.CFG/VCAMTA Ara2 implementation (4 lanes, 1 or 4 CAMTA per lane). The runner builds the Verilator simulator for `camta_parallel=0/1`, issues all five configuration images via v8 and `.word 0xfe800057`, and evaluates each via v2->v4 `.word 0xfa200257`. It captures exact 16-bit outputs, errors against reference functions, cycle counts for CFG only and vector setup/load+CFG, and checks bit-exact A/B outputs.

Data extraction relies on the existing `Core Test *** FAILED *** (tohost = N)` testbench print for deliberate nonzero result returns. Each output extraction recompiles the small application and runs a simulation; a complete 16-sample both-architecture run has roughly 190 simulations and may be slow.

**Limitations:** No RVV timing rerun is included; the earlier 214-vs-220-cycle `exp` VL16 discrepancy remains open. The input sample set is a **16-point numerical spot-check per function**, including region thresholds, not exhaustive coverage. Larger domain sweeps and comparison to the *actual* FPGA output traces are recommended before claiming FPGA/RISC-V bit-exactness. This package does not modify RTL or the existing benchmark harness.
