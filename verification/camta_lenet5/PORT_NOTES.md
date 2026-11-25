# MQLeNet-5 to Ara2: source inspection and reproducibility gate

Source: `mqlenet5(4).zip` supplied by the user, inspected 2026-11-09. This is an **audit package**, not a claimed working Ara inference port.

## Actual network

- Input: 28×28×1 grayscale image (main.cpp).
- Conv 5×5×1→6, bias + tanh, 2×2 average pool.
- Conv 5×5×6→16, bias + tanh, 2×2 average pool.
- Dense 256→120, bias + tanh.
- Dense 120→84, bias + tanh.
- Dense 84→10, bias; softmax with exp.
- `mqlenet.hpp` defines 13 layers. Binary weights are loaded and quantized by **external library code** (`ReadWeights`, `Quantise`, `Kernels::*`). These functions are not in the uploaded ZIP.

## Critical numerical consistency gates

1. `config.hpp` sets `kQT[] = {16,6}` for all network layers: `ap_fixed<16,6>` means **Q6.10**, not Q5.11.
2. `executers/camta_types.h` sets `data_t = ap_fixed<16,5>` (**Q5.11**). `RunCamtaModel` converts between these two representations.
3. `camta.hpp` uses a **specific tanh profile**: ODD, limits 1.25 and 3.5, Horner/Horner/CONST.
4. `camta.hpp` uses a **specific exp profile** for softmax: NONE, limits -4 and -1, CONST/Horner/Horner, input clamp [-8,0]. This differs from the generic Alveo exp profile [-1,1].
5. `ap_fixed` truncation, overflow, accumulator widths, pooling, and tensor ordering must be confirmed against host results. Do not infer them from layer shapes.
6. `mnist-output-10000.bin` is not necessarily raw labels; inspect the original `DataContainer` and test harness before interpreting the file.

## Original files absent from uploaded ZIP

- The 10 trained layer weight/bias `.bin` files listed in `main.cpp`.
- MNIST input and reference labels.
- `DataContainer`, `ReadWeights`, `Quantise`, `Kernels::Conv2D`, `Kernels::Dense`, `Kernels::Pooling`, `Kernels::ElementWise`, and original binary data layout implementation.

## Immediate step

From `~/MScThesis/ara-camta`, run:

```bash
python3 verification/camta_lenet5/audit_assets.py
```

It searches the nearby original `camta_evaluation` repository, checks expected weight sizes, records SHA256 hashes, and writes `asset_manifest.json`.

Once verified, implement a **host golden-vector exporter** using original `camta_evaluation` APIs to preserve exact quantization and expected intermediate tensors, then the Ara bare-metal inference application. Test 1 image, 10, 100, and 10,000 as feasible. Report accuracy, total cycles, nonlinear cycles, and CAMTA configuration cycles for RVV/arch_0/arch_1.

Neither the host-side C++ with `ap_fixed` + `std::filesystem` nor the HLS `camta()` function can be treated as drop-in Ara2 bare-metal RTL calls.
