# MQLeNet-5 on Ara2 — classification and cycle sweep

This package introduces two new apps and a resumable sweep runner. Existing passing
apps and all RTL remain unchanged.

From `~/MScThesis/ara-camta`:

```
tar -xzf mqlenet5_ara2_inference_sweep_v1.tar.gz
python3 verification/camta_lenet5/run_inference_sweep.py --samples 1 10 --metrics accuracy --resume
python3 verification/camta_lenet5/run_inference_sweep.py --samples 1 --metrics total tanh exp cfg exec --resume
python3 verification/camta_lenet5/run_inference_sweep.py --samples 100 --metrics accuracy --resume
```

The 100-image stage can take hours under Verilator. Each metric independently
simulates the entire network. `--resume` avoids repeating completed rows.
Use `--backends sw arch0 arch1` by default or restrict backends if troubleshooting.

Metrics measured with `rdcycle` inside the target: `total` = full inference
(excluding result bookkeeping) average cycles/image; `tanh` and `exp` = nonlinear
processing and integer Q-format conversion; `cfg` = CAMTA.CFG cycles; `exec` =
vector instructions and store/fence cycles (subset of nonlinear processing).
Do not sum overlapping counters. These are *not* external wallclock timings.

The runner performs the host classification gate on each stage. It does NOT
require 100% MNIST accuracy; instead it requires Ara's number-correct to match
host for the same subset. It does not prove per-image prediction equivalence.

Accuracy is not verified independently against the original ap_fixed C-model
on every sample; the earlier 10/10 host reference is the current reference.
There are no bit-exact layer trace comparisons yet.

Since `hardware/simv` exposes only a scalar `tohost` return, the runner recompiles
the apps per metric and repeats full RTL simulation. This is intentionally slow
but avoids relying on memory introspection or editing the testbench.

Run `--samples 100 --metrics accuracy` first before spending substantially more
simulation time on cycle profiling of 100 images.

Results are written incrementally to
`verification/camta_lenet5/results/inference_sweep/inference_sweep.{csv,json}`.

**Important:** The old host numerical model and CAMTA port do not yet have a
bit-exact layer comparison to the original Xilinx ap_fixed model. This suite
measures the current port, and does not establish 99.04% full-MNIST accuracy.
