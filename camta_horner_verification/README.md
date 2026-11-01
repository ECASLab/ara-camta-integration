# CAMTA x^2 end-to-end application verification

This tests **Horner mode degree 2** with identical region configurations:
`a3=0, a2=2048, a1=0, a0=0` (Q5.11), giving `y=x*x`.
Symmetry NONE; all regions HORNER. The test intentionally uses values whose squares are exactly representable in Q5.11.

From the repository root, copy the extracted `camta_horner_verification` folder into the repository and run:

```bash
bash camta_horner_verification/run_square.sh
```

The runner changes `hardware/tb/ara_testharness.sv`'s **simulation-only bootstrap** configuration, compiles the C test to `apps/bin/camta_square`, rebuilds Verilator, and launches the test. It logs each phase.

**Important:** The active configuration is selected by the simulation harness, NOT by software. This demonstrates the configured polynomial datapath but does not verify software-accessible runtime reconfiguration.

To restore the original identity bootstrap:

```bash
python3 camta_horner_verification/set_test_config.py identity
make -C hardware verilate
```

The C application performs four independent `VCAMTA` instructions at VL 16, 64, 128, 16, respectively, and checks every result. It uses no printf/puts/newlib console calls. It returns 1, 2, 3, or 4 when a case has at least one mismatch. `tohost=2` could thus represent an application failure, not necessarily illegal instruction; use additional trap instrumentation for ambiguity.

**Limitations:** A successful run demonstrates multiword, four-lane application-level data processing and sequential operation acceptance. It does **not** independently verify individual lane-done timings or forcibly create VRF backpressure. Add a waveform/assertion test that monitors each lane's actual done and granted writeback events before claiming staggered-completion/backpressure verification.

Do not run the identity test while the square configuration is active; its expected results differ.
