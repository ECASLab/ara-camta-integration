#!/usr/bin/env python3
"""Switch Ara's simulation-only boot configuration between IDENTITY and x^2.

Does not change actual CAMTA RTL or introduce a software-accessible CSR/MMIO.
"""
from pathlib import Path
import argparse
import re

parser = argparse.ArgumentParser()
parser.add_argument("mode", choices=["square", "identity"])
parser.add_argument("--repo", default=".")
a = parser.parse_args()
p = Path(a.repo) / "hardware/tb/ara_testharness.sv"
s = p.read_text()

# MSB->LSB: symmetry, thresholds, degree fields, mode fields, 12 coefficients.
# Three regions share polynomial x^2: a3=0,a2=2048,a1=0,a0=0.
fields = [0, 0, 0, 2, 2, 2, 0, 0, 0]
widths = [3, 16, 16, 2, 2, 2, 2, 2, 2]
for _ in range(3):
    fields.extend([0, 2048, 0, 0])
    widths.extend([16, 16, 16, 16])
assert sum(widths) == 239
packed = 0
for value, width in zip(fields, widths):
    assert 0 <= value < (1 << width)
    packed = (packed << width) | value
assert packed.bit_length() <= 239
square = f"239'h{packed:060x}"
identity = "{3'b000, 32'b0, 6'b0, 6'b11_11_11, 192'b0}"

# Existing harness contains CamtaIdentityCfg; keep name to avoid rewriting ports.
pattern = r"(localparam\s+logic\s+\[238:0\]\s+CamtaIdentityCfg\s*=\s*)([^;]+)(;)"
m = re.search(pattern, s)
if not m:
    raise SystemExit("ERROR: CamtaIdentityCfg localparam not found in test harness. No changes made.")
value = square if a.mode == "square" else identity
updated = s[:m.start(2)] + value + s[m.end(2):]
p.write_text(updated)
print(f"Set CAMTA simulation boot config to {a.mode.upper()} in {p}")
print(f"x^2 packed configuration: {square}")
