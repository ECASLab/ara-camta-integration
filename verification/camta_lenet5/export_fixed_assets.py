#!/usr/bin/env python3
"""Export Q6.10 quantized weights and MNIST images; no RTL or source edits."""
from pathlib import Path
import argparse, struct, math, json
ROOT=Path(__file__).resolve().parents[2]
SRC=Path.home()/'MScThesis/camta_evaluation/examples/lenet5'
FILES=[('w0','layer_0_conv_6-1-5-5.bin',150),('b0','layer_1_add_6-.bin',6),('w1','layer_2_conv_16-6-5-5.bin',2400),('b1','layer_3_add_16-.bin',16),('w2','layer_4_dense_120-256.bin',30720),('b2','layer_5_add_120-.bin',120),('w3','layer_6_dense_84-120.bin',10080),('b3','layer_7_add_84-.bin',84),('w4','layer_8_dense_10-84.bin',840),('b4','layer_9_add_10-.bin',10)]
def rd(path,n):
    raw=path.read_bytes()
    if len(raw)!=n*4: raise ValueError(f'{path}: wrong size {len(raw)} versus {n*4}')
    return struct.unpack('<'+str(n)+'f',raw)
def q6(x):
    if not math.isfinite(x): raise ValueError('nonfinite model input')
    r=math.floor(float(x)*1024.0)
    return ((r+32768)%65536)-32768
def arr(f,name,values):
    f.write(f'static const int16_t {name}[{len(values)}] __attribute__((aligned(64))) = {{\n')
    for k in range(0,len(values),18): f.write('  '+', '.join(map(str,values[k:k+18]))+',\n')
    f.write('};\n')
def main():
    p=argparse.ArgumentParser();p.add_argument('--samples',type=int,default=10);p.add_argument('--source',type=Path,default=SRC);a=p.parse_args()
    if not 1<=a.samples<=100: raise ValueError('samples must be between 1 and 100')
    out=ROOT/'apps/camta_lenet5_fixed/generated.h';out.parent.mkdir(parents=True,exist_ok=True)
    inp=rd(a.source/'model-tests/mnist-input-10000.bin',10000*784)[:a.samples*784]
    labels=rd(a.source/'model-tests/mnist-output-10000.bin',10000)[:a.samples]
    assert all(v.is_integer() and 0<=v<=9 for v in labels), 'Unexpected label encoding'
    with out.open('w') as f:
        f.write('/* Generated Q6.10 integer data; original float32 files preserved. */\n#pragma once\n#include <stdint.h>\n')
        f.write(f'#define LENET_SAMPLES {a.samples}\n')
        for name,path,n in FILES: arr(f,name,list(map(q6,rd(a.source/'model-weights'/path,n))))
        arr(f,'images',list(map(q6,inp)))
        f.write('static const uint8_t expected_labels[LENET_SAMPLES] = {'+', '.join(str(int(x)) for x in labels)+'};\n')
    manifest={'samples':a.samples,'labels':list(map(int,labels)),'format':'Q6.10, floor quantization, signed 16-bit wrap','header':str(out)}
    (ROOT/'verification/camta_lenet5/fixed_asset_manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print(f'PASS: exported {a.samples} images and 10 tensors into {out}')
if __name__=='__main__':main()
