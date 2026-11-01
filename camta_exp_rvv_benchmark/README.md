# CAMTA vs RVV — exp (Q5.11) benchmark

Reuses the actual application structure and cycle extraction method from the passing optimized tanh benchmark. Uses the recovered exp profile from the historical CAMTA configuration script: NONE symmetry, thresholds -4 and -1, CONST/HORNER/HORNER, degrees 0/3/3, coefficients ordered (a3,a2,a1,a0):

- Region 0, `x < -4`: (0, 0, 0, 10) — CONST
- Region 1, `-4 <= x <= -1`: (32, 336, 1252, 1692) — cubic
- Region 2, `x > -1`: (210, 948, 2032, 2048) — cubic

All values are signed Q5.11 integers. The model uses the 24-bit Q9.15 CAMTA Horner accumulator and the same arithmetic right shifts. Test input domain is [-8,0]. This is a historical, **not the final thesis-optimized exp profile**. Scalar reference accuracy is separately reported from CAMTA-RVV bit-exact equivalence.

## Run

From Ara repository root:

```bash
unzip -o camta_exp_rvv_benchmark.zip
bash camta_exp_rvv_benchmark/run.sh
bash camta_exp_rvv_benchmark/measure.sh  # only after PASS
```

`run.sh` uses the existing Ara build commands, commits the profile in the simulation harness, compares CAMTA and RVV against the independent scalar reference for VL 16, 64, 128, 256, and restores the application and harness on exit. `measure.sh` temporarily installs this source, uses the `tohost` cycle extraction technique, and restores the original application source and harness, generating `camta_exp_cycle_logs/`.

**Measurement boundaries:** both compute paths include vector input load, function evaluation, result store, and fence; commit/programming overhead and initialization are excluded. This is a single selected RVV baseline, not a globally optimal RVV implementation. The RVV program still performs vector-wide polynomial arithmetic for constant-region elements, then overwrites the constant results.

**Important:** Our scripts rely on the testbench boot-time `CamtaIdentityCfg` literal established by the prior CAMTA integration, and require `CAMTA_ENABLE_EXPERIMENTAL=1` in the Ara build. No permanent RTL modifications should be made.
