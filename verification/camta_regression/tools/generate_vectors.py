#!/usr/bin/env python3
"""Independent bit-exact, integer-only reference for CAMTA 4-stage core.
This models the observed RTL arithmetic widths, not a floating-point polynomial."""
import argparse, random
from pathlib import Path
MASK16=(1<<16)-1
MASK24=(1<<24)-1

def signed(v,bits):
    v &= (1<<bits)-1
    return v-(1<<bits) if v & (1<<(bits-1)) else v

def encode(cfg):
    sym,left,right,degs,modes,coefs=cfg
    fields=[(sym,3),(left,16),(right,16)]
    fields += [(d,2) for d in degs]
    fields += [(m,2) for m in modes]
    fields += [(c,16) for region in coefs for c in region]
    word=0
    for val,width in fields: word=(word<<width)|(val&((1<<width)-1))
    assert word.bit_length()<=239
    return word

def model(x,cfg):
    sym,left,right,degs,modes,coefs=cfg
    x=signed(x,16)
    is_neg=(sym in (1,2,3,4)) and x<0
    xeval=signed(-x,16) if is_neg else x
    region=0 if xeval<left else 2 if xeval>right else 1
    degree=degs[region]; mode=modes[region]
    a3,a2,a1,a0=(signed(c,16) for c in coefs[region])
    if mode==3: y=xeval
    elif mode==2: y=0
    elif mode==1: y=a0
    else:
        # Horner ACC_W=24 ACC_F=15, DATA_F=11, align shift 4.
        # stage1 product 16x16, arithmetic >>>7, low 24 bits retained.
        def acc(v): return signed(v,24)
        if degree==3:
            term2=acc(acc((a3*xeval)>>7)+acc(a2<<4))
        elif degree==2:
            term2=acc(a2<<4)
        else: # RTL default: degree code 0 maps to degree 1
            term2=0
        term1=acc(acc((term2*xeval)>>11)+acc(a1<<4))
        result=acc(acc((term1*xeval)>>11)+acc(a0<<4))
        y=signed(result>>4,16)
    if is_neg:
        if sym==1: y=signed(-y,16)
        elif sym==2: y=signed(2048-y,16)
        elif sym==3: y=signed(y-xeval,16)
    return signed(y,16)

def generate(n,seed):
    r=random.Random(seed)
    edge=[-32768,-32767,-16384,-4097,-4096,-4095,-2049,-2048,-2047,-1,0,1,2047,2048,2049,4095,4096,4097,16384,32766,32767]
    out=[]
    for i in range(n):
        sym=(i//7)%5
        # Mix different degrees, coefficients, symmetries, region boundaries, modes.
        degs=[1+(i+j)%3 for j in range(3)]
        modes=[(i//13+j)%4 for j in range(3)]
        # Every 4th group exercises all-Horner; every 9th all_CONST.
        if (i//37)%4==0: modes=[0,0,0]
        if (i//41)%9==1: modes=[1,1,1]
        if (i//53)%7==0: degs=[1,2,3]
        left,right=-2048,2048
        coefs=[]
        for j in range(3):
            if (i//23)%5==0:
                vals=[r.choice([-32768,-16000,-2048,-1,0,1,2048,16000,32767]) for _ in range(4)]
            else:
                vals=[r.randint(-4096,4096) for _ in range(4)]
            coefs.append(vals)
        cfg=(sym,left,right,degs,modes,coefs)
        x=edge[i%len(edge)] if i%3==0 else r.randint(-32768,32767)
        out.append((x,encode(cfg),model(x,cfg)))
    # Structured exhaustive combinations across all regions, 5 symmetries and 3 Horner degrees.
    for sym in range(5):
        for degree in (1,2,3):
            for x in edge:
                cfg=(sym,-2048,2048,[degree]*3,[0]*3,[[3072,-1024,819,137],[-1666,2048,-777,99],[1300,-2750,1131,-45]])
                out.append((x,encode(cfg),model(x,cfg)))
    return out

def main():
    p=argparse.ArgumentParser(); p.add_argument('--output',default='tb/vectors.txt');p.add_argument('--samples',type=int,default=2048);p.add_argument('--seed',type=lambda s:int(s,0),default=0xCA4712);args=p.parse_args()
    vec=generate(args.samples,args.seed)
    path=Path(args.output);path.parent.mkdir(parents=True,exist_ok=True)
    with path.open('w') as f:
        for x,cfg,y in vec: f.write(f'{x&65535:04x} {cfg:060x} {y&65535:04x}\n')
    print(f'Generated {len(vec)} deterministic vectors in {path}; reference=bit-exact RTL arithmetic')
if __name__=='__main__':main()
