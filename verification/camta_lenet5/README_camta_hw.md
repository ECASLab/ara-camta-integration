# MQLeNet-5 software-only CAMTA integration — initial classification gate

This is a **separate** bare-metal test application (`apps/camta_lenet5_hw`). It does not edit the RTL, hardware Makefiles, existing LeNet tests, or original `camta_evaluation`.

Its neural-network computation is copied from the previously passing Q6.10 portable C implementation; it changes only the nonlinear function backend on RISC-V. On host it follows the original software arithmetic model.

Uses original MQLeNet-5 `tanh` profile (ODD, 1.25/3.5) and `exp` profile (NONE, −4/−1 thresholds, domain [−8,0]) packed with the same 239-bit mapping as the independently tested `CAMTA.CFG` instruction. Config register is shared; reconfiguration is issued when switching between `tanh` and `exp`, with vector processing chunked at VL ≤ 256. Measures `lenet_camta_cfg_cycles`, `lenet_camta_exec_cycles`, and `lenet_total_cycles` in target memory, though the **initial runner only extracts the classification count via tohost**.

Run from `~/MScThesis/ara-camta`:

```bash
python3 verification/camta_lenet5/run_camta_hw.py --samples 1
python3 verification/camta_lenet5/run_camta_hw.py --samples 1 --simulate --arch 0
```

Once arch_0 returns 1/1, run `--arch 1` to test parallel hardware. Rebuilding Verilator with `-B` is intentional to avoid the previously discovered stale architecture bug. Simulation may be slow. Do not proceed to 10/100/10000 images before this accuracy gate passes.

**Limitations:** The software numerical port has only been validated by classification, not bit-exact layer tracing against the original Xilinx `ap_fixed` model. This first hardware smoke verifies only classification; numerical tensor equality, detailed runtime cycle extraction, and full dataset accuracy are separate subsequent steps. In particular, do not treat a 1/1 pass as an accuracy estimate.
