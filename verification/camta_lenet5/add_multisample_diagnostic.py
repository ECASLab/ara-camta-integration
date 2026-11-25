#!/usr/bin/env python3
"""Add one-simulation LeNet multi-image diagnostic; software-only, idempotent."""
from pathlib import Path

root = Path(__file__).resolve().parents[2]
hw = root / 'apps/camta_lenet5_sweep_hw/main.c'
runner = root / 'verification/camta_lenet5/run_inference_sweep.py'

src = hw.read_text()
a = ' int correct=0;uint64_t start=readcycle();'
b = '  correct+=(pred==expected_labels[i]);'
c = ' if(LENET_REPORT_MODE==0)measurement=(uint64_t)correct;'
if 'lenet_mismatch_mask' not in src:
    for old in (a,b,c):
        if src.count(old) != 1:
            raise SystemExit(f'ERROR: expected unique source anchor {old!r}; no modifications made.')
    src = src.replace(a, ' uint32_t lenet_mismatch_mask=0;\n'+a)
    src = src.replace(b, b+'\n  if(i<20 && pred!=expected_labels[i])lenet_mismatch_mask |= (1u<<i);')
    src = src.replace(c, c+'\n if(LENET_REPORT_MODE==6)measurement=((uint64_t)lenet_finished<<20)|lenet_mismatch_mask;')
    hw.write_text(src)
    print('PATCH: hardware-backend application diagnostic added')
else:
    print('SKIP: application diagnostic already present')

s = runner.read_text()
old = "'cfg': 4, 'exec': 5}"
new = "'cfg': 4, 'exec': 5, 'diagnostic': 6}"
if "'diagnostic': 6" not in s:
    if s.count(old)!=1:
        raise SystemExit('ERROR: runner metric anchor not found')
    s=s.replace(old,new)
    old2="                unit = 'correct_images' if metric == 'accuracy' else 'average_cycles_per_image'"
    new2="""                if metric == 'diagnostic':
                    finished = value >> 20
                    mismatch = value & ((1 << 20) - 1)
                    print(f'[diagnostic] {backend} N={samples}: finished={finished}, '
                          f'first-20 mismatch_bitmap=0x{mismatch:05x}, '
                          f'wrong_indices={[i for i in range(min(samples,20)) if mismatch & (1<<i)]}',
                          flush=True)
                    if finished != samples:
                        raise RuntimeError(f'Incomplete execution: finished={finished}, requested={samples}')
                unit = ('packed_finished_and_mismatch_bitmap' if metric == 'diagnostic'
                        else 'correct_images' if metric == 'accuracy' else 'average_cycles_per_image')"""
    if s.count(old2)!=1:
        raise SystemExit('ERROR: runner decoding anchor not found')
    s=s.replace(old2,new2)
    runner.write_text(s)
    print('PATCH: sweep runner diagnostic metric added')
else:
    print('SKIP: runner diagnostic already present')
print('PASS: software-only diagnostic installed; no RTL changed')
