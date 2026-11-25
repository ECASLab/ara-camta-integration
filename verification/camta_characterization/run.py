#!/usr/bin/env python3
"""Two-architecture software reconfiguration correctness/performance campaign.

Run from repository root. Does not modify CAMTA RTL or commit Git changes.
Existing benchmark wrappers temporarily swap application sources; those wrappers
restore their original sources via EXIT traps.
"""
from pathlib import Path
from datetime import datetime, timezone
import argparse, csv, json, os, re, subprocess, sys

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / 'apps/camta_characterization/main.c'
OUT = ROOT / 'verification/camta_characterization/results'
MARKER = '    return 0;\n}'
SIM_RE = re.compile(r'Core Test \*\*\* (?:FAILED|SUCCESS) \*\*\* \(tohost = (\d+)\)')
BENCH_RE = re.compile(r'^(CAMTA|RVV)\s+VL=\s*(\d+):\s*(\d+) cycles', re.M)


def run(args, log, *, env=None, expected_zero=True):
    with log.open('w') as fh:
        p = subprocess.run(args, cwd=ROOT, env=env, stdout=fh, stderr=subprocess.STDOUT)
    if expected_zero and p.returncode:
        raise RuntimeError(f'Command failed (rc={p.returncode}): {" ".join(map(str,args))}; see {log}')
    return p.returncode


def read_tohost(log):
    matches = SIM_RE.findall(log.read_text(errors='replace'))
    if len(matches) != 1:
        raise RuntimeError(f'Missing/ambiguous tohost result: {log}')
    return int(matches[0])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--skip-benchmarks', action='store_true', help='Only check configuration behavior and measure CFG cycles')
    args = parser.parse_args()
    if not APP.is_file():
        raise RuntimeError(f'Missing {APP}; extract package at repository root')
    if not (ROOT / 'verification/camta_cfg_full/run.sh').is_file():
        raise RuntimeError('Existing CAMTA.CFG verification runner missing')
    original = APP.read_bytes()
    source = original.decode('utf-8')
    if source.count(MARKER) != 1:
        raise RuntimeError('Could not uniquely locate characterization return marker')
    OUT.mkdir(parents=True,exist_ok=True)
    environment = os.environ.copy()
    environment['PATH'] = str(ROOT / 'install/verilator/bin') + os.pathsep + environment.get('PATH','')
    report = {'utc':datetime.now(timezone.utc).isoformat(), 'baseline_commit':None, 'configuration':{}, 'benchmarks':{}}
    try:
        p = subprocess.run(['git','rev-parse','--short','HEAD'],cwd=ROOT,text=True,capture_output=True,check=True)
        report['baseline_commit']=p.stdout.strip()
        # Run existing structural regressions once, not once per configuration.
        for name, script in [('gather','verification/camta_cfg/run.sh'),('core','verification/camta_regression/run.sh'),('bridge','verification/camta_bridge/run.sh'),('parallel','verification/camta_parallel/run.sh')]:
            print(f'[regression] {name}',flush=True)
            run(['bash',script],OUT/f'regression_{name}.log',env=environment)
        # Build configurations independently. The app uses the same 239-bit
        # images and identical instruction code for A and B.
        for parallel in (0,1):
            tag = f'arch_{parallel}'
            print(f'[architecture] {tag}: building Ara2',flush=True)
            run(['make','-C','hardware','verilate',f'camta_parallel={parallel}'],OUT/f'{tag}_build.log',env=environment)
            values = []
            try:
                # Fully functional test (zero tohost denotes success).
                run(['make','-C','apps','-B','bin/camta_characterization'],OUT/f'{tag}_app.log',env=environment)
                run(['make','-C','hardware','simv','app=camta_characterization'],OUT/f'{tag}_functional.log',env=environment)
                if read_tohost(OUT/f'{tag}_functional.log') != 0:
                    raise RuntimeError(f'{tag}: ZERO/IDENTITY/RELU/ABS functional assertions failed')
                print(f'[architecture] {tag}: functional PASS',flush=True)
                # Bare-metal tohost extraction. Nonzero return deliberately
                # makes the simulator print FAILED; its numeric tohost is data.
                for i in range(10):
                    APP.write_text(source.replace(MARKER,f'    return (int)measurements[{i}];\n}}',1))
                    run(['make','-C','apps','-B','bin/camta_characterization'],OUT/f'{tag}_{i}_app.log',env=environment)
                    run(['make','-C','hardware','simv','app=camta_characterization'],OUT/f'{tag}_{i}_sim.log',env=environment,expected_zero=False)
                    n = read_tohost(OUT/f'{tag}_{i}_sim.log')
                    limit = 1_000_000 if i < 8 else 2_147_483_648
                    if not 0 < n <= limit:
                        raise RuntimeError(f'{tag}, measurement {i}: implausible {n}')
                    values.append(n)
                    print(f'  sample {i}: {n}',flush=True)
            finally:
                APP.write_bytes(original)
                run(['make','-C','apps','-B','bin/camta_characterization'],OUT/f'{tag}_restore_app.log',env=environment)
            report['configuration'][tag] = {'cfg_instruction_cycles': dict(zip(('zero','identity','tanh','exp','relu','abs','zero_again','identity_again'),values[:8])), 'fingerprints':dict(zip(('tanh','exp'),values[8:]))}
        a = report['configuration']['arch_0']['fingerprints']
        b = report['configuration']['arch_1']['fingerprints']
        if a != b:
            raise RuntimeError(f'Architecture A/B nonlinear output fingerprints DIFFER: A={a} B={b}')
        print('[comparison] tanh and exp A/B fingerprints match: PASS',flush=True)
        if not args.skip_benchmarks:
            paths = [('tanh','camta_tanh_rvv_const_optimized/measure.sh'),('exp','camta_exp_rvv_benchmark/measure.sh')]
            for parallel in (0,1):
                for name, script in paths:
                    env = environment.copy()
                    env['CAMTA_PARALLEL']=str(parallel)
                    log = OUT / f'benchmark_{name}_arch_{parallel}.log'
                    print(f'[benchmark] {name} architecture {parallel}',flush=True)
                    run(['bash',script],log,env=env)
                    found = BENCH_RE.findall(log.read_text(errors='replace'))
                    vals = {f'{family}_{vl}':int(cycles) for family,vl,cycles in found}
                    if len(vals) != 8:
                        raise RuntimeError(f'Expected 8 CAMTA/RVV measurements, got {len(vals)}; see {log}')
                    report['benchmarks'][f'{name}_arch_{parallel}']=vals
            for name in ('tanh','exp'):
                r0=report['benchmarks'][f'{name}_arch_0']
                r1=report['benchmarks'][f'{name}_arch_1']
                for vl in (16,64,128,256):
                    if r0[f'RVV_{vl}'] != r1[f'RVV_{vl}']:
                        print(f'WARNING: RVV reference changed for {name} VL={vl}',file=sys.stderr)
        (OUT/'summary.json').write_text(json.dumps(report,indent=2)+'\n')
        with (OUT/'summary.csv').open('w',newline='') as fh:
            writer=csv.writer(fh)
            writer.writerow(['function','VL','CAMTA_A_cycles','CAMTA_B_cycles','RVV_A_cycles','RVV_B_cycles','A_to_B_speedup'])
            for name in ('tanh','exp'):
                if f'{name}_arch_0' not in report['benchmarks']: continue
                a=report['benchmarks'][f'{name}_arch_0']; b=report['benchmarks'][f'{name}_arch_1']
                for vl in (16,64,128,256):
                    ca,cb=a[f'CAMTA_{vl}'],b[f'CAMTA_{vl}']
                    writer.writerow([name,vl,ca,cb,a[f'RVV_{vl}'],b[f'RVV_{vl}'],round(ca/cb,5)])
        print(f'PASS: Phase 1/2 completed; report: {OUT}/summary.json',flush=True)
    finally:
        # Safety net if interrupted by Python exceptions.
        if APP.read_bytes()!=original:
            APP.write_bytes(original)

if __name__=='__main__':
    try: main()
    except Exception as exc:
        print(f'FAIL: {exc}',file=sys.stderr)
        sys.exit(2)
