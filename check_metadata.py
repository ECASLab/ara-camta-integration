#!/usr/bin/env python3
# Independent arithmetic checks for metadata expectations, NOT an RTL simulation.
WORDS=16
for vd in (0,1,7,31):
 for vl in range(1,65):
  positions=[]
  for cursor in range(0,vl,4):
   mask=sum((1<<j) for j in range(4) if cursor+j<vl)
   be=sum((3<<(j*2)) for j in range(4) if mask & (1<<j))
   positions.append((vd*WORDS+cursor//4, mask,be,cursor+4>=vl))
  assert positions[-1][3]
  assert sum(int(bool(mask & (1<<j))) for _,mask,_,_ in positions for j in range(4)) == vl
  assert all(addr < (vd+1)*WORDS for addr,_,_,_ in positions)
print('PASS: reference metadata cases')
