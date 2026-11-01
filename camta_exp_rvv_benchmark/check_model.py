#!/usr/bin/env python3
"""Exhaustively verify recovered exp profile and arithmetic widths on [-8,0]."""
import math
Q=2048
C=((0,0,0,10),(32,336,1252,1692),(210,948,2032,2048))
errors=[]
regions=[0,0,0]
products=[0,0,0]
for x in range(-8*Q,1):
    region=0 if x < -4*Q else 2 if x > -Q else 1
    regions[region]+=1
    a3,a2,a1,a0=C[region]
    if region==0:
        y=a0
    else:
        p3=a3*x
        term2=(p3>>7)+(a2<<4)
        p2=term2*x
        term1=(p2>>11)+(a1<<4)
        p1=term1*x
        result=(p1>>11)+(a0<<4)
        y=result>>4
        for i,p in enumerate((p3,p2,p1)):
            products[i]=max(products[i],abs(p))
            assert -(1<<31)<=p<(1<<31),'RVV 32-bit product overflow'
        for v in (term2,term1,result):
            assert -(1<<23)<=v<(1<<23),'CAMTA 24-bit accumulator overflow'
    assert -32768<=y<=32767,'Q5.11 output overflow'
    errors.append(y/Q-math.exp(x/Q))
assert all(regions)
print('PASS: exp profile: exhaustive Q5.11 [-8,0], 3 regions, no 24/32-bit overflow')
print('Region counts:',regions,'max magnitude of products:',products)
print('Reference errors vs exp: RMSE %.8f MAE %.8f MaxAE %.8f' %
      (math.sqrt(sum(z*z for z in errors)/len(errors)),
       sum(abs(z) for z in errors)/len(errors), max(abs(z) for z in errors)))
print('NOTE: this is the recovered older exp profile, not the thesis final optimized fit.')
