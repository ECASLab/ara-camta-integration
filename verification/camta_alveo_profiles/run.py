#!/usr/bin/env python3
"""Software CAMTA.CFG + VCAMTA regression for the ORIGINAL Alveo rank-1 profiles.

Compiles a new application only; does not edit RTL or existing benchmarks.
RISC-V simulator tohost extraction: one 16-bit result per invocation.
The final application is restored even on failure.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT=Path(__file__).resolve().parents[2]
HERE=Path(__file__).resolve().parent
APP=ROOT/'apps/camta_alveo_profiles/main.c'
RESULTS=HERE/'results'
MARKER='  return 0;\n}'
RE=re.compile(r'Core Test \*\*\* (?:FAILED|SUCCESS) \*\*\* \(tohost = (\d+)\)')
FUNCS=['gelu','tanh','sigmoid','swish','exp']


def run(args, log, env, allow_failure=False):
    with log.open('w') as f:
        p=subprocess.run(args,cwd=ROOT,env=env,stdout=f,stderr=subprocess.STDOUT)
    if p.returncode and not allow_failure:
        raise RuntimeError(f'command failed rc={p.returncode}: {" ".join(args)}; inspect {log}')


def capture(text, expr, arch, kind):
    if text.count(MARKER)!=1:
        raise RuntimeError('Cannot uniquely locate unmodified main() return; source not changed')
    APP.write_text(text.replace(MARKER,f'  return (int)({expr});\n}}',1))
    tag=f'arch_{arch}_{kind}'
    run(['make','-C','apps','-B','bin/camta_alveo_profiles'], RESULTS/f'{tag}_build.log', ENV)
    log=RESULTS/f'{tag}_sim.log'
    run(['make','-C','hardware','simv','app=camta_alveo_profiles'],log,ENV,allow_failure=True)
    m=RE.findall(log.read_text(errors='replace'))
    if len(m)!=1:
        raise RuntimeError(f'Expected one tohost value, got {len(m)}: {log}')
    return int(m[0])


def ref(fn,x):
    if fn=='tanh':return math.tanh(x)
    if fn=='sigmoid':return 1/(1+math.exp(-x))
    if fn=='swish':return x/(1+math.exp(-x))
    if fn=='exp':return math.exp(x)
    if fn=='gelu':return .5*x*(1+math.tanh(math.sqrt(2/math.pi)*(x+.044715*x*x*x)))
    raise KeyError(fn)


def numerical(fn,inputs,outs):
    rows=[]
    for raw,y in zip(inputs,outs):
        x=raw/2048.0; expected=ref(fn,x); actual=y/2048.0
        rows.append({'input_raw':raw,'x':x,'output_raw':y,'y':actual,
                     'reference':expected,'absolute_error':abs(actual-expected),
                     'signed_error':actual-expected})
    return {'n':len(rows),'mae':sum(r['absolute_error'] for r in rows)/len(rows),
            'rmse':math.sqrt(sum(r['signed_error']**2 for r in rows)/len(rows)),
            'maxae':max(r['absolute_error'] for r in rows),'rows':rows}


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--samples',type=int,default=16,choices=[4,8,12,16],
                        help='Number of samples extracted per function (default 16)')
    parser.add_argument('--arch',choices=['both','0','1'],default='both')
    parser.add_argument('--smoke-only',action='store_true',help='Run initial functionality only; no tohost extraction')
    args=parser.parse_args()
    profile=HERE/'profiles.json'; manifest=HERE/'packed_manifest.json'
    doc=json.loads(profile.read_text()); packed=json.loads(manifest.read_text())
    if hashlib.sha256(profile.read_bytes()).hexdigest()!=packed['profiles_sha256']:
        raise RuntimeError('profiles.json checksum changed since C generation; regenerate package')
    if not APP.exists():raise RuntimeError('App source missing; extract archive at repository root')
    original=APP.read_bytes(); source=original.decode('utf-8')
    if source.count(MARKER)!=1:raise RuntimeError('App source is not pristine; no changes made')
    RESULTS.mkdir(exist_ok=True)
    global ENV
    ENV=os.environ.copy()
    ENV['PATH']=str(ROOT/'install/verilator/bin')+os.pathsep+ENV.get('PATH','')
    report={'timestamp_utc':datetime.now(timezone.utc).isoformat(),
            'source':'Original Alveo SCALAR_CAMTA_OPT_V4/SW/camta.cpp rank-1 MaxAE profiles',
            'source_sha256':packed['profiles_sha256'],
            'note':'All test cases configured through software CAMTA.CFG. Timings measured with CSRR around instruction and setup/load+instruction. No RTL edits.',
            'architectures':{}}
    archs=[0,1] if args.arch=='both' else [int(args.arch)]
    try:
        for arch in archs:
            print(f'[build] arch_{arch}: Verilator',flush=True)
            run(['make','-C','hardware','verilate',f'camta_parallel={arch}'],RESULTS/f'arch_{arch}_verilate.log',ENV)
            APP.write_bytes(original)
            run(['make','-C','apps','-B','bin/camta_alveo_profiles'],RESULTS/f'arch_{arch}_app.log',ENV)
            log=RESULTS/f'arch_{arch}_smoke.log'
            run(['make','-C','hardware','simv','app=camta_alveo_profiles'],log,ENV)
            m=RE.findall(log.read_text(errors='replace'))
            if m!=['0']:raise RuntimeError(f'arch_{arch}: unexpected smoke test tohost {m}')
            print(f'[smoke] arch_{arch}: PASS (all five runtime configurations and executions)',flush=True)
            if args.smoke_only:continue
            entry={}
            for j,fn in enumerate(FUNCS):
                raws=packed['functions'][fn]['samples_q5_11_raw'][:args.samples]
                vals=[]
                for i in range(args.samples):
                    code=capture(source,f'(uint16_t)observed[{j}][{i}] + 1u',arch,f'{fn}_sample_{i:02d}')
                    if not 1<=code<=65536:raise RuntimeError(f'Invalid 16-bit observed tohost {fn}[{i}]={code}')
                    raw=code-1
                    vals.append(raw-65536 if raw>=32768 else raw)
                hashval=capture(source,f'hashes[{j}]',arch,f'{fn}_hash')
                cfgcycles=capture(source,f'cfg_cycles[{j}]',arch,f'{fn}_cfg')
                totalcycles=capture(source,f'cfg_total_cycles[{j}]',arch,f'{fn}_cfg_total')
                if not 1<=hashval<=2147483648:raise RuntimeError(f'Invalid hash {fn}={hashval}')
                if not (0<cfgcycles<100000 and cfgcycles<=totalcycles<100000):
                    raise RuntimeError(f'Invalid cfg cycles {fn}={cfgcycles}, total={totalcycles}')
                errors=numerical(fn,raws,vals)
                entry[fn]={'config_hex_239':packed['functions'][fn]['configuration_hex_239'],
                           'fingerprint':hashval,'cfg_instruction_cycles':cfgcycles,
                           'cfg_setup_load_instruction_cycles':totalcycles,'numerical':errors}
                print(f'[arch_{arch}] {fn:8s}: n={args.samples:2d} MAE={errors["mae"]:.7g} RMSE={errors["rmse"]:.7g} MaxAE={errors["maxae"]:.7g} CFG={cfgcycles} totalCFG={totalcycles}',flush=True)
            report['architectures'][f'arch_{arch}']=entry
        if args.arch=='both' and not args.smoke_only:
            for fn in FUNCS:
                a=report['architectures']['arch_0'][fn]
                b=report['architectures']['arch_1'][fn]
                aa=[r['output_raw'] for r in a['numerical']['rows']]
                bb=[r['output_raw'] for r in b['numerical']['rows']]
                if aa!=bb or a['fingerprint']!=b['fingerprint']:
                    raise RuntimeError(f'A/B MISMATCH for {fn}: A={aa}, B={bb}')
                print(f'[A/B bit-exact] {fn}: PASS',flush=True)
            report['a_b_exact_match']=True
        if not args.smoke_only:
            (RESULTS/'alveo_regression.json').write_text(json.dumps(report,indent=2)+'\n')
            print(f'PASS: Alveo profiles software CAMTA.CFG characterization: {RESULTS}/alveo_regression.json',flush=True)
        else:
            print('PASS: smoke-only execution',flush=True)
    finally:
        if APP.read_bytes()!=original:APP.write_bytes(original)
        # Rebuild normal ELF after temporary return-value instrumentation.
        run(['make','-C','apps','-B','bin/camta_alveo_profiles'],RESULTS/'restored_app_build.log',ENV)

if __name__=='__main__':
    try:main()
    except Exception as e:
        print(f'FAIL: {e}',file=sys.stderr)
        sys.exit(2)
