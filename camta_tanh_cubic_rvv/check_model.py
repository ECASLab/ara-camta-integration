#!/usr/bin/env python3
"""Independent exhaustive fixed-point/range validation for [-4,+4] Q5.11."""
import math
q=2048
coeffs=((-76,-552,2202,-10),(54,-476,1416,614),(0,0,0,2046))
maxs=[0]*5
errors=[]
def acc24(x):
    assert -(1<<23)<=x<(1<<23),f'24-bit overflow: {x}'
    return x
for inp in range(-4*q,4*q+1):
    x=abs(inp)
    a3,a2,a1,a0=coeffs[0 if x<2560 else 2 if x>7168 else 1]
    s1=acc24(((a3*x)>>7)+(a2<<4))
    s2=acc24(((s1*x)>>11)+(a1<<4))
    s3=acc24(((s2*x)>>11)+(a0<<4))
    maxs=[max(maxs[0],abs(a3*x)),max(maxs[1],abs(s1*x)),max(maxs[2],abs(s2*x)),max(maxs[3],abs(s1)),max(maxs[4],abs(s2))]
    assert abs(s1*x)<2**31 and abs(s2*x)<2**31,'RVV 32-bit product would overflow'
    raw=(s3>>4)*(1 if inp>=0 else -1)
    assert -32768<=raw<=32767
    errors.append(raw/q-math.tanh(inp/q))
print('PASS: exhaustive [-4,+4] Q5.11, no 24-bit accumulator or 32-bit MAC overflow')
print('Max |MAC products|, acc intermediate:',maxs)
print('MQLeNet tanh profile vs mathematical tanh: RMSE %.8f MAE %.8f MaxAE %.8f'%(
    math.sqrt(sum(e*e for e in errors)/len(errors)),sum(map(abs,errors))/len(errors),max(map(abs,errors))))
print('NOTE: these are this profile\'s errors, not the thesis H/H/H 3/3/2 published metrics')
