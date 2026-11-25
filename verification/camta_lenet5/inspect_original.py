#!/usr/bin/env python3
"""Analyze original MQLeNet implementation and established host outputs.
Read only: no changes to original source, Ara applications or RTL.
Run from ara-camta root. Writes report under verification/camta_lenet5/results.
"""
from pathlib import Path
import json, re, struct, subprocess, shutil
HOME=Path.home(); repo=HOME/'MScThesis/camta_evaluation'
root=Path(__file__).resolve().parents[2]
out=root/'verification/camta_lenet5/results'
out.mkdir(parents=True,exist_ok=True)
refbin=repo/'builddir/examples/mqlenet5/mqlenet5'
weights=repo/'examples/lenet5/model-weights'
inputs=repo/'examples/lenet5/model-tests/mnist-input-10000.bin'
labels=repo/'examples/lenet5/model-tests/mnist-output-10000.bin'
ref_log=Path('/tmp/mqlenet5_reference_100.log')
N=100
for p in (refbin,weights,inputs,labels):
    if not p.exists():raise SystemExit(f'MISSING: {p}')
if ref_log.exists():
    log=ref_log.read_text(errors='replace')
    preds=[int(m.group(2)) for m in re.finditer(r'result\s+(\d+):\s+(\d+)',log)]
    if len(preds)!=N or 'LeNet execute:' not in log:
        print('[reference] prior log incomplete, rerunning original host executable')
        log=''
else: log=''
if not log:
    cmd=[str(refbin),str(weights),str(inputs),str(N)]
    p=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=180)
    log=p.stdout
    if p.returncode:raise SystemExit(f'Original host executable failed rc={p.returncode}: {log[-1600:]}')
    ref_log.write_text(log)
    preds=[int(m.group(2)) for m in re.finditer(r'result\s+(\d+):\s+(\d+)',log)]
assert len(preds)==N, f'Expected {N} predictions, got {len(preds)}'
raw=labels.read_bytes()[:4*N]
lab_f=struct.unpack('<'+str(N)+'f',raw)
if all(float(int(x))==x and 0<=x<=9 for x in lab_f): truth=[int(x) for x in lab_f]
else: truth=list(struct.unpack('<'+str(N)+'I',raw))
correct=sum(a==b for a,b in zip(preds,truth))
print(f'[original MQLeNet+CAMTA] {correct}/{N} correct ({correct/N:.1%}), {len(preds)} predictions')
print('[first 10] predictions:',preds[:10],'labels:',truth[:10])
# Discover actual source definitions (not filenames alone). These files are needed to
# reconstruct quantization, tensor ordering and operator rounding on Ara.
needles={
 'Quantise':r'\bQuantise\s*\(',
 'Conv2D kernel':r'(?:class|struct)\s+Conv2D|\bConv2D\s*\(',
 'Dense kernel':r'(?:class|struct)\s+Dense|\bDense\s*\(',
 'Pooling kernel':r'(?:class|struct)\s+Pooling|\bPooling\s*\(',
 'ReadWeights':r'\bReadWeights\s*\(',
 'SoftmaxCAMTA':r'\bSoftmaxCAMTA\b',
 'ElementWise_CAMTA':r'\bElementWise(?:2D)?_CAMTA\b',
}
# Use source paths only; bound work by ignoring builddir, git, and datasets.
files=[]
for d in (repo/'include',repo/'src',repo/'examples/mqlenet5'):
    if d.is_dir():files.extend(p for p in d.rglob('*') if p.is_file() and p.suffix in ('.hpp','.h','.cpp','.cc','.c'))
findings={k:[] for k in needles}
for file in files:
    try:s=file.read_text(errors='replace')
    except OSError:continue
    for title,pat in needles.items():
        for m in list(re.finditer(pat,s))[:8]:
            line=s.count('\n',0,m.start())+1
            findings[title].append({'file':str(file.relative_to(repo)),'line':line})
# Collect short source excerpts in a separate report for precise porting.
extract=[]
for title, matches in findings.items():
    extract.append('=== '+title+' ===')
    for item in matches[:6]:
        src=repo/item['file']
        try: lines=src.read_text(errors='replace').splitlines()
        except OSError: continue
        n=item['line']; lo=max(1,n-4); hi=min(len(lines),n+15)
        extract.append(f'--- {item["file"]}:{n} ---')
        extract.extend(f'{j:5d} {lines[j-1]}' for j in range(lo,hi+1))
(out/'original_kernel_excerpts.txt').write_text('\n'.join(extract)+'\n')
for name,matches in findings.items():
    print(f'[{name}] '+(', '.join(f'{x["file"]}:{x["line"]}' for x in matches[:12]) if matches else 'NOT LOCATED'))
report={'reference':{'samples':N,'correct':correct,'accuracy':correct/N,'predictions':preds,'labels':truth},'source_locations':findings,'notes':['Q6.10 ap_fixed<16,6> in config.hpp; CAMTA uses Q5.11 and does explicit conversions','The original code calls Quantise() during Load; a float-only port does not preserve this','Must verify source tensor ordering, rounding, overflow and pooling before rebuilding Ara inference','Softmax may affect probabilities but should not be omitted if comparing full nonlinear-function latency','No RTL changes']}
path=out/'original_reference_inspection.json'
path.write_text(json.dumps(report,indent=2)+'\n')
print('[saved]',path)
print('[saved]',out/'original_kernel_excerpts.txt')
print('[next] Share source_locations for Quantise, Conv2D, Dense, Pooling, ReadWeights; these determine the port semantics.')
