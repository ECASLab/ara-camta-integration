# LeNet-5 to Ara2: FLOAT32 topology smoke (stage 1)

**No RTL files are changed.** Extract into `~/MScThesis/ara-camta`.

This stage consumes existing trained FLOAT32 weight binaries and MNIST FLOAT32 input binaries under
`~/MScThesis/camta_evaluation/examples/lenet5`, exporting an exact IEEE-754 C header.

Commands, all from `~/MScThesis/ara-camta`:

```
python3 verification/camta_lenet5/export_assets.py --samples 1
python3 verification/camta_lenet5/run_float_smoke.py
```

On successful toolchain integration, the runner prints an actual 1-image classification count and logs `float_smoke.json`.
For a small accuracy check, use `--samples 10` or `--samples 100` and rebuild/rerun;
RTL simulation may be slow, particularly with scalar `tanhf`.

## Important technical limitations

- This is NOT a CAMTA performance benchmark and NOT yet Q6.10 parity with the source's `ap_fixed<16,6>`.
- Original source uses 13 layers and 4 tanh stages, original float32 training weights, 28x28 input.
- The original file names suggest OIHW convolution and output-major FC layouts; these are **assumptions** until original `Kernels::Exact::{Conv2D,Dense}` indexing is inspected or numerical predictions match a reference.
- This smoke omits explicit exp-based softmax since softmax does not change argmax. The completed CAMTA experiment must include it to validate exp and configuration switching.
- Ara's `apps/Makefile` may need an app registration similar to `camta_alveo_rvv` if it does not discover new application directories automatically. The runner prints the exact build log to diagnose that; it does not edit existing Makefiles.
- Bare-metal `tanhf()` requires libm linking; depending on toolchain flags it might fail. Fix software link configuration, not RTL.
- `mnist-output-10000.bin` is automatically checked as float32 or int32 scalar labels.
- Q6.10 truncation/wrap and intermediate accumulation must be determined from original kernels before quantized accuracy claims.

## Next stage

Only after baseline accuracy is established, implement Q6.10 kernels, confirm exact intermediate rounding, then replace 4 tanh stages and final exp via the already-tested Q5.11 CAMTA.CFG and CAMTA execution interface. Both arch_0/arch_1 require separately forced Verilator rebuilds.
