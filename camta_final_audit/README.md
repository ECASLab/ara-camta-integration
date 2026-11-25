# CAMTA–Ara integration: source-grounded completion audit

Baseline reviewed: `ara_camta_final_integration.tar.gz`, reconstructed by applying in sequence the multi-lane, live bridge, and command-admission patches. This is not a verified copy of the live WSL working tree. Existing user-reported Verilator/hello_world/exp PASS results verify compatibility, **not** a CAMTA instruction.

## Blocking conditions

1. `hardware/src/ara_dispatcher.sv` experimental `funct6=111110` case assigns `VCAMTA` but explicitly sets `illegal_insn = 1'b1`; no software instruction executes.
2. `hardware/src/lane/lane.sv` bridge ports `config_committed_i(1'b0)` and `config_i('0)` prevent all legitimate CAMTA bridge command acceptance. `camta_shared_config.sv` exists but is not instantiated at Ara top level; no runtime stage/commit programming path is implemented.
3. `hardware/src/lane/lane_sequencer.sv` emits registered `vfu_operation_valid_o`; `camta_cmd_ready_i` gates the *earlier* PE request but a ready pulse need not remain true when the registered command reaches the bridge. The command must be held until bridge acceptance; otherwise it can be silently lost.
4. The supported operand subset is unmasked SEW16 LMUL1 with lane-local `vstart` divisible by 4; `camta_issue_metadata.sv` rejects zero-length commands and nonconforming cases. Upstream ISA legality and retirement must be consistent with those restrictions. In particular vstart nonzero/alignment must be checked globally.
5. Existing CAMTA completion bookkeeping was modified to accumulate lane completion pulses; its ID ownership and zero-work-lane semantics require an actual multi-lane directed test. General `hello_world`/`exp` regressions do not exercise it.
6. A physical software-visible config mechanism requires an architectural choice (custom scalar instruction, CSR/mmio, or other accelerator control interface). An ad hoc top-level test port is not equivalent to a software-programmable reconfigurable accelerator.

## End-to-end acceptance test

- Configure a known bit-exact Q5.11 identity mode and confirm configuration commit acknowledgment.
- Execute a real legal `VCAMTA` instruction with `vl` at least 4 across 4 lanes. Compare every written element and untouched bytes against reference.
- Repeat using a nontrivial HORNER configuration, including negative inputs and region boundaries.
- Verify configurations cannot change mid-instruction and commands are held under backpressure.
- Verify `vl` not divisible by number of lanes, zero-work lanes, multiple instruction IDs, and multi-lane completion under uneven writeback grants.
- Confirm instruction retire count is exactly one and no other VFU's counters are decremented.
- Run full Verilator build and pre-existing Ara regressions.

**Status:** not end-to-end integrated or tested; do not mark complete until the legal opcode, config programming, retention, and directed instruction test pass.
