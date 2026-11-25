#!/usr/bin/env python3
"""Extract existing CAMTA/RVV mcycle measurements using Ara's tohost ABI.

The bare-metal testbench has no semihosting. We temporarily replace the
program's success return with each cycle counter in turn, then read tohost.
The simulator reports nonzero tohost as FAILED; that is expected here.
Always restores original main.c and rebuilds the normal application.
"""
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
SRC = ROOT / 'apps/camta_tanh_rvv/main.c'
LOGS = ROOT / 'camta_cycle_extract_logs'
MARKER = '    return 0;\n}'
LENS = (16,64,128,256)

def call(args, logfile):
    with logfile.open('w') as f:
        proc = subprocess.run(args, cwd=ROOT, stdout=f, stderr=subprocess.STDOUT)
    return proc.returncode


def main():
    if not SRC.is_file():
        sys.exit(f'Missing {SRC}')
    original = SRC.read_bytes()
    text = original.decode('utf-8')
    if text.count(MARKER) != 1:
        sys.exit('Cannot safely locate unique success return in main.c; nothing changed')
    LOGS.mkdir(exist_ok=True)
    result = {}
    try:
        for family, array in (('CAMTA','tanh_camta_cycles'), ('RVV','tanh_rvv_cycles')):
            for i, vl in enumerate(LENS):
                code = f'    return (int){array}[{i}];\n}}'
                SRC.write_text(text.replace(MARKER,code,1))
                label=f'{family.lower()}_{vl}'
                build=LOGS / f'{label}_build.log'
                sim=LOGS / f'{label}_sim.log'
                if call(['make','-C','apps','-B','bin/camta_tanh_rvv'],build) != 0:
                    raise RuntimeError(f'Application build failed; inspect {build}')
                sim_rc=call(['make','-C','hardware','simv','app=camta_tanh_rvv'],sim)
                output=sim.read_text(errors='replace')
                matches=re.findall(r'Core Test \*\*\* (?:FAILED|SUCCESS) \*\*\* \(tohost = (\d+)\)',output)
                if len(matches)!=1:
                    raise RuntimeError(f'Cannot identify unique tohost value (simulation rc={sim_rc}); inspect {sim}')
                cycles=int(matches[0])
                if not 0 < cycles < 1_000_000_000:
                    raise RuntimeError(f'Unexpected cycle count {cycles}; inspect {sim}')
                result[family,i]=cycles
                print(f'{family:5} VL={vl:3}: {cycles:8} cycles',flush=True)
        print('\nVL  CAMTA_cycles  RVV_cycles  RVV/CAMTA (preliminary)')
        for i,vl in enumerate(LENS):
            ca,rv=result['CAMTA',i],result['RVV',i]
            print(f'{vl:<3} {ca:>12} {rv:>11} {rv/ca:>12.3f}x')
        print('\nCAUTION: RVV timing includes scalar preprocessing, CAMTA timing does not.')
    except Exception as exc:
        print(f'ERROR: {exc}', file=sys.stderr)
        return 1
    finally:
        SRC.write_bytes(original)
        restore=LOGS/'restore_normal_build.log'
        rc=call(['make','-C','apps','-B','bin/camta_tanh_rvv'],restore)
        if rc:
            print(f'WARNING: Normal application rebuild failed; inspect {restore}',file=sys.stderr)
        else:
            print('Original main.c restored and normal ELF rebuilt.')
    return 0

if __name__=='__main__':
    sys.exit(main())
