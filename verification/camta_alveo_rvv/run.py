#!/usr/bin/env python3
"""Bit-exact RVV baseline versus original Alveo CAMTA configurations.

Every measurement requires smoke PASS (all 2320 outputs, per architecture).
Physical hardware rebuild forced and variant verified. No RTL edits.
"""
import csv, json, os, re, subprocess, sys
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
APP=ROOT/'apps/camta_alveo_rvv/main.c'
OUT=ROOT/'verification/camta_alveo_rvv/results'
MARKER='  return 0;\n}'
TOHOST=re.compile(r'Core Test \*\*\* (?:FAILED|SUCCESS) \*\*\* \(tohost = (\d+)\)')
FUNCS=['gelu','tanh','sigmoid','swish','exp']
VLS=[16,64,128,256]
ENV=os.environ.copy()
ENV['PATH']=str(ROOT/'install/verilator/bin')+os.pathsep+ENV.get('PATH','')

def cmd(argv, tag, allow_nonzero=False):
    log=OUT/(tag+'.log')
    with log.open('w') as fp:
        p=subprocess.run(argv,cwd=ROOT,env=ENV,stdout=fp,stderr=subprocess.STDOUT)
    if p.returncode and not allow_nonzero:
        raise RuntimeError(f'Failed: {argv}; inspect {log}')
    return log

def sim(tag, nonzero=False):
    log=cmd(['make','-C','hardware','simv','app=camta_alveo_rvv'],tag,allow_nonzero=True)
    matches=TOHOST.findall(log.read_text(errors='replace'))
    if len(matches)!=1:
        raise RuntimeError(f'Cannot extract unique tohost: {log}; values={matches}')
    v=int(matches[0]);
    if not nonzero and v!=0:
        slot, idx=divmod(v-1,256)
        f,k=divmod(slot,4)
        hint=(f'{FUNCS[f]} VL={VLS[k]} element={idx}' if f<5 else f'code={v}')
        raise RuntimeError(f'RVV output mismatch or application failure: {hint}; see {log}')
    return v

def extract(source, arch, f, k, arr):
    expr=f'(uint32_t){arr}[{f}][{k}]'
    APP.write_text(source.replace(MARKER, f'  return (int)({expr});\n}}',1))
    tag=f'arch_{arch}_{FUNCS[f]}_{VLS[k]}_{arr}'
    cmd(['make','-C','apps','-B','bin/camta_alveo_rvv'],tag+'_build')
    v=sim(tag+'_sim',nonzero=True)
    if not 0<v<1_000_000:
        raise RuntimeError(f'Bad extracted {arr}={v} in {tag}')
    return v

def main():
    OUT.mkdir(exist_ok=True,parents=True)
    original=APP.read_bytes()
    source=original.decode()
    if source.count(MARKER)!=1:
        raise RuntimeError('Application source not pristine')
    report={'scope':'All five original Alveo MaxAE profiles; VL=16,64,128,256',
            'verification':'Full per-element RVV==CAMTA check for every function and VL before measurement',
            'benchmark':'RVV load, region/coefficient selection, fixed-point polynomial, symmetry, store and fence; CAMTA CFG excluded from timed region',
            'caveat':'RVV baseline evaluates all region modes through a generic polynomial datapath, without CAMTA-specific fast bypasses.',
            'architectures':{},'comparison':[]}
    try:
        for arch in (0,1):
            print(f'[build] arch_{arch} (forced Verilator rebuild)',flush=True)
            APP.write_bytes(original)
            build=cmd(['make','-C','hardware','-B','verilate',f'camta_parallel={arch}'],f'arch_{arch}_verilate')
            lines=[s for s in build.read_text(errors='replace').splitlines()
                   if 'bender script flist-plus' in s and '--define NR_LANES=' in s]
            if not lines or ('--define CAMTA_FOUR_WAY=1' in lines[0])!=bool(arch):
                raise RuntimeError(f'Cannot validate architecture variant: {build}')
            print(f'[variant] arch_{arch}: CAMTA_FOUR_WAY={arch}',flush=True)
            cmd(['make','-C','apps','-B','bin/camta_alveo_rvv'],f'arch_{arch}_app')
            sim(f'arch_{arch}_smoke')
            print(f'[smoke] arch_{arch}: PASS, all 2320 element comparisons',flush=True)
            entry={}
            for f, fn in enumerate(FUNCS):
                entry[fn]={}
                for k, vl in enumerate(VLS):
                    ca=extract(source,arch,f,k,'camta_cycles')
                    rv=extract(source,arch,f,k,'rvv_cycles')
                    entry[fn][str(vl)]={'camta_cycles':ca,'rvv_cycles':rv,'rvv_over_camta':rv/ca}
                    print(f'[arch_{arch}] {fn:8} VL={vl:3}: CAMTA={ca:4} RVV={rv:5} speedup={rv/ca:.3f}x',flush=True)
            report['architectures'][f'arch_{arch}']=entry
        for fn in FUNCS:
            for vl in VLS:
                a=report['architectures']['arch_0'][fn][str(vl)]
                b=report['architectures']['arch_1'][fn][str(vl)]
                report['comparison'].append({'function':fn,'VL':vl,
                    'rvv_arch_0':a['rvv_cycles'],'rvv_arch_1':b['rvv_cycles'],
                    'camta_arch_0':a['camta_cycles'],'camta_arch_1':b['camta_cycles'],
                    'speedup_vs_rvv_arch_0':round(a['rvv_over_camta'],6),
                    'speedup_vs_rvv_arch_1':round(b['rvv_over_camta'],6)})
        (OUT/'rvv_comparison.json').write_text(json.dumps(report,indent=2)+'\n')
        with (OUT/'rvv_comparison.csv').open('w',newline='') as fp:
            w=csv.DictWriter(fp,fieldnames=list(report['comparison'][0]));w.writeheader();w.writerows(report['comparison'])
        print(f'PASS: matched RVV/CAMTA outputs; {OUT}/rvv_comparison.json',flush=True)
    finally:
        APP.write_bytes(original)
        cmd(['make','-C','apps','-B','bin/camta_alveo_rvv'],'restored_app_build')

if __name__=='__main__':
    try: main()
    except Exception as e:
        print(f'FAIL: {e}',file=sys.stderr)
        sys.exit(2)
