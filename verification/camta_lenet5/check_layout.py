#!/usr/bin/env python3
"""Host-only float LeNet-5 layout experiment. Never modifies Ara or CAMTA RTL.
Compares four plausible trained-weight layouts using the *same* MNIST data.
This does not establish agreement with the original quantized implementation.
"""
import argparse, math, struct, time
from pathlib import Path

FILES = [
 ('layer_0_conv_6-1-5-5.bin',150), ('layer_1_add_6-.bin',6),
 ('layer_2_conv_16-6-5-5.bin',2400), ('layer_3_add_16-.bin',16),
 ('layer_4_dense_120-256.bin',30720), ('layer_5_add_120-.bin',120),
 ('layer_6_dense_84-120.bin',10080), ('layer_7_add_84-.bin',84),
 ('layer_8_dense_10-84.bin',840), ('layer_9_add_10-.bin',10),
]

def read_floats(path,count):
    raw=path.read_bytes()
    if len(raw)<4*count: raise ValueError(f'{path}: requires {4*count} bytes, got {len(raw)}')
    return struct.unpack_from('<'+str(count)+'f',raw)

def get_labels(path,n):
    raw=path.read_bytes()[:n*4]
    f=struct.unpack('<'+str(n)+'f',raw)
    if all(math.isfinite(x) and 0<=x<=9 and x==int(x) for x in f):return [int(x) for x in f],'float32'
    w=struct.unpack('<'+str(n)+'I',raw)
    if all(0<=x<=9 for x in w): return list(w),'uint32'
    raise ValueError('Labels not recognized as float32 or uint32 class indices')

def conv(inp,H,W,Cin,weights,bias,Cout,layout):
    oh,ow=H-4,W-4; out=[0.]*(oh*ow*Cout)
    # Flatten weights into per-output-channel 5x5xCin kernels, once per test layout.
    kernel=[]
    for oc in range(Cout):
        z=[]
        for ky in range(5):
            for kx in range(5):
                for ic in range(Cin):
                    if layout=='OIHW': idx=((oc*Cin+ic)*5+ky)*5+kx
                    else: idx=((ky*5+kx)*Cin+ic)*Cout+oc
                    z.append(weights[idx])
        kernel.append(z)
    for oy in range(oh):
        for ox in range(ow):
            patch=[inp[((oy+ky)*W+ox+kx)*Cin+ic]
                   for ky in range(5) for kx in range(5) for ic in range(Cin)]
            base=(oy*ow+ox)*Cout
            for oc in range(Cout):
                z=bias[oc]
                for a,b in zip(patch,kernel[oc]):z+=a*b
                out[base+oc]=math.tanh(z)
    return out

def pool(inp,H,W,C):
    out=[0.]*((H//2)*(W//2)*C)
    for y in range(H//2):
        for x in range(W//2):
            for c in range(C):
                p=lambda yy,xx:inp[(yy*W+xx)*C+c]
                out[(y*(W//2)+x)*C+c]=.25*(p(2*y,2*x)+p(2*y,2*x+1)+p(2*y+1,2*x)+p(2*y+1,2*x+1))
    return out

def dense(inp,Nout,w,b,layout,activate):
    Nin=len(inp); out=[]
    for o in range(Nout):
        z=b[o]
        if layout=='OI':
            off=o*Nin
            for i,x in enumerate(inp):z+=x*w[off+i]
        else:
            for i,x in enumerate(inp):z+=x*w[i*Nout+o]
        out.append(math.tanh(z) if activate else z)
    return out

def predict(img,weights,conv_layout,dense_layout):
    w0,b0,w1,b1,w2,b2,w3,b3,w4,b4=weights
    x=conv(img,28,28,1,w0,b0,6,conv_layout)
    x=pool(x,24,24,6)
    x=conv(x,12,12,6,w1,b1,16,conv_layout)
    x=pool(x,8,8,16)
    x=dense(x,120,w2,b2,dense_layout,True)
    x=dense(x,84,w3,b3,dense_layout,True)
    x=dense(x,10,w4,b4,dense_layout,False)
    return max(range(10),key=lambda i:x[i])

def main():
    p=argparse.ArgumentParser()
    p.add_argument('--source',type=Path,default=Path.home()/'MScThesis/camta_evaluation/examples/lenet5')
    p.add_argument('--samples',type=int,default=10)
    args=p.parse_args()
    if not 1<=args.samples<=100: raise ValueError('Use 1 to 100 samples for this diagnostic')
    weights=[read_floats(args.source/'model-weights'/filename,count) for filename,count in FILES]
    images=read_floats(args.source/'model-tests/mnist-input-10000.bin',784*args.samples)
    labels,encoding=get_labels(args.source/'model-tests/mnist-output-10000.bin',args.samples)
    print('Data: samples=',args.samples,'labels encoding=',encoding, 'label sequence=',labels[:10])
    print('Image[0] min/max=',min(images[:784]),max(images[:784]))
    print('First 10 pixels:', [round(x,4) for x in images[:10]])
    results=[]
    for cl,dl in [('OIHW','OI'),('HWIO','IO'),('HWIO','OI'),('OIHW','IO')]:
        t=time.monotonic(); predictions=[]
        for n in range(args.samples):
            predictions.append(predict(images[n*784:(n+1)*784],weights,cl,dl))
        correct=sum(a==b for a,b in zip(predictions,labels))
        results.append((correct,cl,dl))
        print(f'conv={cl:4s}, dense={dl:2s}: {correct}/{args.samples} '
              f'({100*correct/args.samples:.1f}%)  predictions={predictions[:10]} '
              f'elapsed={time.monotonic()-t:.1f}s',flush=True)
    print('Best observed:',sorted(results,reverse=True)[0])
    print('NOTE: float-layout check only; original Q6.10 / CAMTA accuracy still unverified.')

if __name__=='__main__':main()
