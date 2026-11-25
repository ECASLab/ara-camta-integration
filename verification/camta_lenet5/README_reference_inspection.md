# MQLeNet-5 original inference reference inspection

Run from the `ara-camta` root:

```bash
python3 verification/camta_lenet5/inspect_original.py
```

Uses the already-built **original** executable in `~/MScThesis/camta_evaluation/builddir/examples/mqlenet5/mqlenet5` and reuses `/tmp/mqlenet5_reference_100.log` if complete. It verifies reference accuracy on 100 float32-encoded MNIST labels, discovers source locations for quantization and kernels, and writes a report in `verification/camta_lenet5/results/original_reference_inspection.json`.

This is source reconnaissance and host-reference validation, **not** a port of quantized kernels yet. No RTL is modified, no Verilator runs are triggered, and no hardware or software benchmarks are overwritten.

Next implementation prerequisite: inspect actual original kernel rounding, indexing and quantization code from listed files before translating to standalone Ara software. Do not treat the earlier float smoke accuracy as CAMTA accuracy.
