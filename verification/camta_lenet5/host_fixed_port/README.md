# MQLeNet-5 Q6.10 host-side port validation (software only)

Run from `~/MScThesis/ara-camta`:

```bash
bash verification/camta_lenet5/host_fixed_port/run.sh 10 --trace
```

Uses the actual original model-weight and MNIST float32 binaries on the host. Source operations are translated from the original `include/kernels/{conv2d,dense,pooling}.hpp` and `examples/mqlenet5/executers/camta.{hpp,cpp}`. Assumes `ap_fixed<16,6>` default truncation and wrap, and approximates the `ap_fixed<24,9>` Horner stages in explicit integer arithmetic. **The CAMTA C-model arithmetic and normalization are not proven bit-exact.** This code is intentionally a diagnostic first port and is NOT the claimed application-level Ara2 result. Passing labels does not prove exact fixed-point equivalence. For high-confidence verification, compare intermediate layers against the original reference or run the actual host CAMTA C-model.

Assets are loaded at host runtime. An eventual Ara2 bare-metal build must embed/preload assets, and the validated vector CAMTA instruction configuration must be mapped to the *MQLeNet-specific* `tanh` and `exp` profiles (not the five generic Alveo benchmarks). No RTL changed.
