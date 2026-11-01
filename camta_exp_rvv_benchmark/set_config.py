#!/usr/bin/env python3
"""Set and restore an recovered exp profile for Ara simulation only."""
from pathlib import Path
import argparse, re
p=argparse.ArgumentParser()
p.add_argument('action',choices=('enable','restore'))
p.add_argument('--repo',default='.')
a=p.parse_args()
h=Path(a.repo)/'hardware/tb/ara_testharness.sv'
bak=h.with_suffix('.sv.camta_exp_benchmark_backup')
if a.action=='restore':
    if not bak.exists(): raise SystemExit('Backup missing: '+str(bak))
    h.write_bytes(bak.read_bytes()); bak.unlink()
    print('Restored',h)
    raise SystemExit(0)
if bak.exists(): raise SystemExit('Backup already exists: '+str(bak))
# Same 239-bit MSB->LSB order as existing benchmark config packing:
# symmetry, thresholds, degrees, modes, (a3,a2,a1,a0)*3.
# Profile from earlier MQLeNet-5 tanh CAMTA parameters, NOT the thesis H/H/H fit.
# symmetry NONE; negative signed thresholds -4,-1; degrees 0/3/3,
# modes CONST/HORNER/HORNER. Zero degree is ignored in constant mode.
fields=[(0,3),((-8192)&65535,16),((-2048)&65535,16),
        (0,2),(3,2),(3,2),(1,2),(0,2),(0,2)]
for coeffs in ((0,0,0,10),(32,336,1252,1692),(210,948,2032,2048)):
    fields.extend(((x & 0xffff),16) for x in coeffs)
assert sum(bits for _,bits in fields)==239
cfg=0
for val,bits in fields:
    assert 0<=val<(1<<bits)
    cfg=(cfg<<bits)|val
literal=f"239'h{cfg:060x}"
s=h.read_text()
pattern=r'(localparam\s+logic\s+\[238:0\]\s+CamtaIdentityCfg\s*=\s*)([^;]+)(;)'
m=re.search(pattern,s)
if not m: raise SystemExit('Cannot locate simulation config parameter')
bak.write_bytes(h.read_bytes())
h.write_text(s[:m.start(2)]+literal+s[m.end(2):])
print('CAMTA exp NONE CONST/cubic/cubic configuration:',literal)
