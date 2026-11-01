# CAMTA Ara global retirement monitor

This is a **simulation-only** scoreboard inserted into the real `hardware/src/ara_sequencer.sv`. It checks the actual per-ID lane completion bitmap, guards against early completion, checks matching queue decrement, and **fails** if two CAMTA instruction IDs finish in the same cycle (the current bit-valued counter decrement cannot account for both). It logs completed IDs and simulates the existing square-mode application.

## Installation

From repository root, extract `camta_retirement_monitor.zip`, then:

```sh
git apply --check camta_retirement_monitor/camta_retirement_monitor.patch
git apply camta_retirement_monitor/camta_retirement_monitor.patch
bash camta_retirement_monitor/run_retirement_monitor.sh
```

The script temporarily appends the `CAMTA_RETIRE_MONITOR` build define and restores `hardware/Makefile` afterward. It writes `camta_retire_build.log` and `camta_retire_sim.log`. **The Verilator executable is still instrumented after the script exits**; rebuild with `make -C hardware verilate` to return to the uninstrumented executable.

## Boundaries

- This run checks Ara's actual sequencer and the completed square application, **not** forced VRF stalls.
- `camta_mon_staggered` tracks cycles where some lanes have completed, but is not required to be nonzero by this script.
- Actual global dispatch/retirement is only as strong as the instrumented checks and exercised test scenarios. This does not establish formal proof or all possible instruction-ID reuse patterns.
- To force lane-specific stalls *inside Ara*, further dedicated injection at the writeback arbiter is needed. The standalone four-core stress test does not suffice.
- The source archive predates any unshared local edits; check `git apply --check` before applying.
