#!/usr/bin/env python3
"""Read-only audit of the ORIGINAL MQLeNet-5 host assets before Ara2 port.

Run from ~/MScThesis/ara-camta:
  python3 verification/camta_lenet5/audit_assets.py

No model or dataset files are modified or copied.
"""
import hashlib
import json
import os
import sys
from pathlib import Path

root = Path.home() / 'MScThesis' / 'camta_evaluation'
examples = root / 'examples'
model_dir = examples / 'mqlenet5'

# From model/mqlenet.hpp and main.cpp in uploaded archive; each weight is float.
weights = [
  ('layer_0_conv_6-1-5-5.bin', 5*5*1*6),
  ('layer_1_add_6-.bin', 6),
  ('layer_2_conv_16-6-5-5.bin', 5*5*6*16),
  ('layer_3_add_16-.bin', 16),
  ('layer_4_dense_120-256.bin', 256*120),
  ('layer_5_add_120-.bin', 120),
  ('layer_6_dense_84-120.bin', 120*84),
  ('layer_7_add_84-.bin', 84),
  ('layer_8_dense_10-84.bin', 84*10),
  ('layer_9_add_10-.bin', 10),
]
# Search roots deliberately exclude giant toolchain build trees.
search_roots = [examples / 'lenet5', examples / 'mqlenet5', examples / 'benchmark-lenet5', root / 'model-tests']
search_roots = [p for p in search_roots if p.is_dir()]

def find_all(name):
  found=[]
  for base in search_roots:
    for d,dirs,files in os.walk(base):
      dirs[:] = [x for x in dirs if x not in ('builddir','build','.git','node_modules')]
      if name in files:
        p=Path(d)/name
        if p not in found: found.append(p)
  return found

def describe(p):
  size=p.stat().st_size
  sha=hashlib.sha256()
  with p.open('rb') as f:
    for chunk in iter(lambda:f.read(1024*1024),b''): sha.update(chunk)
  return {'path':str(p),'bytes':size,'sha256':sha.hexdigest()}

report={'original_repository':str(root),'files':[], 'notes':[
  'Uploaded model source uses ap_fixed<16,6> (Q6.10) in kQT, but CAMTA data_t is ap_fixed<16,5> (Q5.11).',
  'Do not switch formats silently: confirm the exact version used for the published accuracy.',
  'Softmax exp profile in this code covers [-8,0], NOT the generic [-1,1] Alveo profile.',
  'Quantisation and flattening order must match the original model runtime, not merely the tensor shapes.'
]}
missing=0
for name,n in weights:
  matches=find_all(name)
  item={'name':name,'purpose':'model weight or bias','elements':n,'expected_raw_float32_bytes':4*n,'candidates':[]}
  for p in matches:
    rec=describe(p)
    rec['matches_raw_float32_size']=rec['bytes']==4*n
    item['candidates'].append(rec)
  if not matches: missing+=1
  report['files'].append(item)
  print(f"{'FOUND' if matches else 'MISSING':7} {name:36} expected={4*n:7} B",flush=True)
  for p in matches: print('         ',p, f'({p.stat().st_size} B)')
for name in ('mnist-input-10000.bin','mnist-output-10000.bin'):
  matches=find_all(name)
  item={'name':name,'purpose':'MNIST data or reference labels','candidates':[describe(p) for p in matches]}
  report['files'].append(item)
  if not matches: missing+=1
  print(f"{'FOUND' if matches else 'MISSING':7} {name}")
  for p in matches: print('         ',p, f'({p.stat().st_size} B)')

out=Path('verification/camta_lenet5/asset_manifest.json')
out.parent.mkdir(parents=True,exist_ok=True)
out.write_text(json.dumps(report,indent=2)+'\n')
print(f'\nAsset manifest: {out}')
print(f'Missing assets: {missing} of {len(report["files"])}')
if missing:
  print('NOTE: Missing files must be identified before full-network inference can be compiled.')
  sys.exit(2)
print('PASS: All named assets located. Binary layouts still require validation.')
