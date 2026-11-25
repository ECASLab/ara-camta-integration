# CAMTA Phase 1+2: correctness and cycle characterization

Run **from the repository root**:

```bash
bash verification/camta_characterization/run.sh
```

Shorter run without repeating the existing RVV benchmarks:

```bash
bash verification/camta_characterization/run.sh --skip-benchmarks
```

Requires Verilator and the existing, verified `CAMTA.CFG` integration. The runner
adds your repo-local `install/verilator/bin` to PATH. It does **not** change any
processor RTL. It reuses the existing benchmarks and restores modified application
C source in `finally` (existing benchmark wrappers also restore their sources).

Results are written to `verification/camta_characterization/results/`:
`summary.json`, `summary.csv`, and per-run build/simulation logs. This directory
should be left untracked.

## What is tested

- ZERO → IDENTITY → TANH → EXP → RELU → ABS → ZERO → IDENTITY software switching
  within **one** binary, including 16 negative/positive Q5.11 samples.
- Bit-exact ZERO/IDENTITY/RELU/ABS checks and comparisons of `tanh` and `exp` fingerprints
  across architectures A/B (fingerprints are not independent numerical oracles).
- Eight measurements of cycles across the `CAMTA.CFG` instruction with `rdcycle`,
  **excluding** the software RVV configuration load and return-to-host overhead.
  This measures the program-visible instruction interval, not the isolated
  controller's stage-to-ack latency. The vector load is issued just before
  the starting counter read, so any pending VRF-load dependency can contribute.
- Existing stress/numerical/bridge/parallel/gather regressions.
- Existing tanh and exp benchmark workloads, on each architecture, with the
  scripts' original load/compute/store/fence measurement boundaries.

## Limitations / follow-up

- The benchmark scripts may not be identical to the files captured earlier;
  verify they respect the `CAMTA_PARALLEL` environment variable before running.
- Inspect the build logs to verify `CAMTA_FOUR_WAY` actually toggled; the script
  requests the flag but cannot attest that the simulator was rebuilt correctly.
- TANH and EXP configuration words were recovered from the user's historical
  benchmark outputs. Their high-precision numerical accuracy is **not** checked
  by the new characterization app. The original bit-exact CAMTA core regression
  remains the arithmetic check; add independent golden-output comparisons before
  claiming application-level numerical accuracy for these particular profiles.
- This tests two pre-existing polynomial approximations and two additional exact
  nonlinear functions (ReLU and absolute value) plus ZERO and IDENTITY.
  GELU, SiLU, and sigmoid still require validated Q5.11 coefficient profiles.
- `rdcycle` counts can differ between runs; report the actual measured values.
- Do not claim the package was simulated here; run it on your Ubuntu machine.
