#!/usr/bin/env python3
"""Set and restore an MQLeNet-5 tanh profile for Ara simulation only."""
from pathlib import Path
import argparse, re
p=argparse.ArgumentParser()
p.add_argument('action',choices=('enable','restore'))
p.add_argument('--repo',default='.')
a=p.parse_args()
h=Path(a.repo)/'hardware/tb/ara_testharness.sv'
bak=h.with_suffix('.sv.camta_cubic_tanh_backup')
if a.action=='restore':
    if not bak.exists(): raise SystemExit('Backup missing: '+str(bak))
    h.write_bytes(bak.read_bytes()); bak.unlink()
    print('Restored',h)
    raise SystemExit(0)
if bak.exists(): raise SystemExit('Backup already exists: '+str(bak))
# Same 239-bit MSB->LSB order as existing benchmark config packing:
# symmetry, thresholds, degrees, modes, (a3,a2,a1,a0)*3.
# Profile from earlier MQLeNet-5 tanh CAMTA parameters, NOT the thesis H/H/H fit.
fields=[(1,3),(2560,16),(7168,16),(3,2),(3,2),(0,2),(0,2),(0,2),(1,2)]
for coeffs in ((-76,-552,2202,-10),(54,-476,1416,614),(0,0,0,2046)):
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
print('MQLeNet tanh ODD cubic/cubic/CONST configuration:',literal)
