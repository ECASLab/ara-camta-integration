#!/usr/bin/env python3
"""Exhaustively prove scalar semantics of optimized constant override on [-4,4]."""
from pathlib import Path
import re
s=Path(__file__).with_name('main.c').read_text()
def g(k):
 m=re.search(r'#define\s+'+k+r'\s+\(?(-?\d+)\)?',s)
 assert m,k
 return int(m.group(1))
L,R=g('LQ'),g('RQ')
coeffs=[[g(f'R{i}_A{j}') for j in (3,2,1,0)] for i in range(3)]
def horner(c,mag):
 a3,a2,a1,a0=c
 t=((a3*mag)>>7)+(a2*16)
 t=((t*mag)>>11)+(a1*16)
 t=((t*mag)>>11)+(a0*16)
 return (t>>4)&0xffff
def sign16(v):return ((v+0x8000)&0xffff)-0x8000
samples=0
for x in range(-8192,8193):
 mag=abs(x)
 r=0 if mag<L else 2 if mag>R else 1
 old=sign16(horner(coeffs[r],mag))
 cubic=horner(coeffs[0] if mag<L else coeffs[1],mag)
 new=sign16(coeffs[2][3] if mag>R else cubic)
 if x<0:
  old=sign16(-old)
  new=sign16(-new)
 assert old==new,(x,old,new)
 samples+=1
print(f'PASS: optimized region2 output substitution is bit-exact for {samples} Q5.11 inputs [-4,4]')
