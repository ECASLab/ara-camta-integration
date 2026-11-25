#!/usr/bin/env python3
"""Final CAMTA characterization: exact A/B samples, mathematical errors,
configuration-inclusive timing, and an independent RVV exp VL16 repeat.

No RTL changes; original application is restored even on Python exceptions.
Run from the repository root with `bash verification/camta_characterization/finalize.sh`.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / 'apps/camta_characterization/main.c'
RESULTS = ROOT / 'verification/camta_characterization/results'
MARKER = '    return 0;\n}'
SIM_RE = re.compile(r'Core Test \*\*\* (?:FAILED|SUCCESS) \*\*\* \(tohost = (\d+)\)')
BENCH_RE = re.compile(r'^(CAMTA|RVV)\s+VL=\s*(\d+):\s*(\d+) cycles', re.M)
INPUT_RAW = [-8192, -6144, -4096, -3072, -2048, -1536, -1024, -512,
             0, 256, 512, 1024, 1536, 2048, 3072, 4096]


def execute(args, log: Path, env, *, allow_nonzero=False):
    with log.open('w') as fh:
        p = subprocess.run(args, cwd=ROOT, env=env, stdout=fh, stderr=subprocess.STDOUT)
    if p.returncode and not allow_nonzero:
        raise RuntimeError(f'rc={p.returncode}: {" ".join(args)}; see {log}')


def tohost(log):
    matches = SIM_RE.findall(log.read_text(errors='replace'))
    if len(matches) != 1:
        raise RuntimeError(f'Expected exactly one tohost result in {log}; found {len(matches)}')
    return int(matches[0])


def fixed16(v):
    return v - 65536 if v >= 32768 else v


def add_output_capture(text):
    anchors = [
        ('    measurements[8] = fingerprint();', 'tanh'),
        ('    measurements[9] = fingerprint();', 'exp'),
    ]
    if text.count('int main(void) {') != 1:
        raise RuntimeError('Cannot find unique main entry')
    text = text.replace('int main(void) {',
        'volatile int16_t observed_tanh[16];\nvolatile int16_t observed_exp[16];\n'
        'int main(void) {', 1)
    for anchor, fn in anchors:
        if text.count(anchor) != 1:
            raise RuntimeError(f'Cannot find unique {fn} fingerprint anchor')
        text = text.replace(anchor, anchor +
            f'\n    for (unsigned k = 0; k < 16; ++k) observed_{fn}[k] = dst[k];', 1)
    return text


def add_total_cfg_timing(text):
    """Instrument from just before vsetivli through the CFG retirement CSRR.
    This measures the architectural software sequence, not isolated memory latency.
    """
    if text.count('static uint64_t configure(const uint64_t *cfg) {') != 1:
        raise RuntimeError('Cannot find configure function')
    if text.count('    uint64_t begin, end;') != 1:
        raise RuntimeError('Cannot find original timing locals')
    if text.count('        "vsetivli zero, 4, e64, m1, ta, ma\\n\\t"') != 1:
        raise RuntimeError('Cannot find original vset instruction')
    if text.count('    return end - begin;') != 1:
        raise RuntimeError('Cannot find timing return')
    text = text.replace('static uint64_t configure(const uint64_t *cfg) {',
        'volatile uint64_t cfg_total_cycles[8];\n'
        'static unsigned cfg_total_idx = 0;\n'
        'static uint64_t configure(const uint64_t *cfg) {', 1)
    text = text.replace('    uint64_t begin, end;', '    uint64_t begin, end, total_begin;', 1)
    # Add an *earlier* rdcycle while leaving the existing timing capture intact.
    text = text.replace('        "vsetivli zero, 4, e64, m1, ta, ma\\n\\t"',
        '        "csrr %3, cycle\\n\\t"\n'
        '        "vsetivli zero, 4, e64, m1, ta, ma\\n\\t"', 1)
    text = text.replace(': "=r"(begin), "=r"(end) : "r"(cfg) : "memory"',
        ': "=r"(begin), "=r"(end), "=&r"(total_begin) : "r"(cfg) : "memory"', 1)
    # The base instruction sequence has positional %2=cfg and %0/%1=start/end.
    # Adding output %2 shifts cfg input to %3; fix the assembler operands.
    text = text.replace('"csrr %3, cycle\\n\\t"', '"csrr %2, cycle\\n\\t"', 1)
    text = text.replace('"vle64.v v8, (%2)\\n\\t"', '"vle64.v v8, (%3)\\n\\t"', 1)
    text = text.replace('    return end - begin;',
        '    if (cfg_total_idx < 8) cfg_total_cycles[cfg_total_idx++] = end - total_begin;\n'
        '    return end - begin;', 1)
    return text


def replacement_return(text, expr):
    if text.count(MARKER) != 1:
        raise RuntimeError('Could not locate unique success return marker')
    return text.replace(MARKER, f'    return (int)({expr});\n}}', 1)


def observe(args, env, source, logtag, expr):
    APP.write_text(replacement_return(source, expr))
    execute(['make','-C','apps','-B','bin/camta_characterization'], RESULTS/f'{logtag}_build.log', env)
    log = RESULTS/f'{logtag}_sim.log'
    execute(['make','-C','hardware','simv','app=camta_characterization'], log, env, allow_nonzero=True)
    return tohost(log)


def reference_report(actual):
    items = {}
    for fn in ('tanh','exp'):
        values = actual[fn]
        rows = []
        for raw, got in zip(INPUT_RAW, values):
            x = raw / 2048.0
            expected_float = math.tanh(x) if fn == 'tanh' else math.exp(x)
            ideal_raw = expected_float * 2048.0
            rounded_raw = round(ideal_raw)
            clamped_raw = max(-32768, min(32767, rounded_raw))
            err = (got / 2048.0) - expected_float
            rows.append({'x_q5_11_raw': raw, 'x': x, 'rtl_q5_11_raw': got,
                         'rtl': got / 2048.0, 'reference': expected_float,
                         'ideal_rounded_q5_11_raw': clamped_raw,
                         'absolute_error': abs(err), 'signed_error': err,
                         'raw_difference_from_rounded_reference': got-clamped_raw})
        sq = sum(row['signed_error']**2 for row in rows)
        items[fn] = {'n': len(rows), 'mae':sum(row['absolute_error'] for row in rows)/len(rows),
                     'rmse':math.sqrt(sq/len(rows)),
                     'max_abs_error':max(row['absolute_error'] for row in rows),
                     'rows':rows}
    return items


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--exp-repeats', type=int, default=2,
                        help='Repeat the existing exp benchmark per architecture (default 2)')
    parser.add_argument('--skip-exp-repeat', action='store_true')
    parser.add_argument('--only-architecture', choices=('0','1'), default=None,
                        help='Development/debug only; final A/B evidence requires both')
    args = parser.parse_args()
    if args.exp_repeats < 1 or args.exp_repeats > 10:
        parser.error('--exp-repeats must be between 1 and 10')
    if not APP.exists():
        raise RuntimeError(f'Missing {APP}; install the prior characterization package first')
    original = APP.read_bytes()
    source = original.decode('utf-8')
    instrumented = add_total_cfg_timing(add_output_capture(source))
    RESULTS.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env['PATH'] = str(ROOT/'install/verilator/bin') + os.pathsep + env.get('PATH','')
    result = {'timestamp_utc':datetime.now(timezone.utc).isoformat(),
              'note':'No RTL edits. 16 Q5.11 inputs per function. Program-level software CFG timing.',
              'architectures':{}, 'rvv_exp_repeats':{}}
    archs = (int(args.only_architecture),) if args.only_architecture is not None else (0,1)
    try:
        for arch in archs:
            tag=f'arch_{arch}'
            print(f'[numerical] {tag}: build and extract 16 tanh + 16 exp samples',flush=True)
            execute(['make','-C','hardware','verilate',f'camta_parallel={arch}'],
                    RESULTS/f'final_{tag}_verilate.log', env)
            samples={}
            for fn in ('tanh','exp'):
                arr=[]
                for i in range(16):
                    logtag=f'final_{tag}_{fn}_{i:02d}'
                    # +1 allows genuine zero outputs to pass via tohost.
                    value=observe(args,env,instrumented,logtag,
                        f'(uint16_t)observed_{fn}[{i}] + 1u')
                    if not 1 <= value <= 65536:
                        raise RuntimeError(f'{logtag}: unexpected output encoding {value}')
                    arr.append(fixed16(value-1))
                samples[fn]=arr
                print(f'[numerical] {tag}: {fn} extracted {len(arr)} outputs',flush=True)
            totals=[]
            for i in range(8):
                value=observe(args,env,instrumented,f'final_{tag}_cfg_total_{i}',
                              f'cfg_total_cycles[{i}]')
                if not 0 < value < 1000000:
                    raise RuntimeError(f'{tag}: invalid configuration total {i} = {value}')
                totals.append(value)
            result['architectures'][tag] = {
                'samples':samples,
                'numerical_vs_high_precision':reference_report(samples),
                'configuration_inclusive_cycles':dict(zip(
                    ('zero','identity','tanh','exp','relu','abs','zero_again','identity_again'),totals)),
            }
            print(f'[cfg] {tag}: vector setup/load + CFG cycles = {totals}',flush=True)
            # Restore original app immediately before any benchmark wrapper runs.
            APP.write_bytes(original)
            execute(['make','-C','apps','-B','bin/camta_characterization'],
                    RESULTS/f'final_{tag}_restore.log', env)
            if not args.skip_exp_repeat:
                records=[]
                for rep in range(args.exp_repeats):
                    log=RESULTS/f'final_exp_{tag}_repeat_{rep+1}.log'
                    e=env.copy(); e['CAMTA_PARALLEL']=str(arch)
                    print(f'[exp RVV repeat] {tag} repetition {rep+1}/{args.exp_repeats}',flush=True)
                    execute(['bash','camta_exp_rvv_benchmark/measure.sh'],log,e)
                    vals={f'{kind}_{vl}':int(n) for kind,vl,n in BENCH_RE.findall(log.read_text(errors='replace'))}
                    if len(vals)!=8:
                        raise RuntimeError(f'Expected 8 CAMTA/RVV cycle readings; see {log}')
                    records.append(vals)
                result['rvv_exp_repeats'][tag]=records
        if len(archs)==2:
            a=result['architectures']['arch_0']['samples']
            b=result['architectures']['arch_1']['samples']
            result['a_b_exact_match']={name:(a[name]==b[name]) for name in ('tanh','exp')}
            print(f'[A/B exact numerical] {result["a_b_exact_match"]}',flush=True)
            if not all(result['a_b_exact_match'].values()):
                raise RuntimeError('A and B differ in extracted Q5.11 samples')
        if result['rvv_exp_repeats']:
            groups={arch: [r['RVV_16'] for r in reps]
                    for arch,reps in result['rvv_exp_repeats'].items()}
            result['exp_rvv_vl16_analysis']={'observed_by_arch':groups,
                'all_equal':len({value for values in groups.values() for value in values})==1}
            print(f'[exp RVV VL16] {groups}',flush=True)
            if not result['exp_rvv_vl16_analysis']['all_equal']:
                print('WARNING: exp RVV VL16 inconsistency persists; preserve logs for investigation',flush=True)
        (RESULTS/'final_characterization.json').write_text(json.dumps(result,indent=2)+'\n')
        print(f'PASS: completed characterization; {RESULTS}/final_characterization.json',flush=True)
        for tag, data in result['architectures'].items():
            for fn,metrics in data['numerical_vs_high_precision'].items():
                print(f'  {tag} {fn}: MAE={metrics["mae"]:.7g}, '
                      f'RMSE={metrics["rmse"]:.7g}, maxAE={metrics["max_abs_error"]:.7g}', flush=True)
    finally:
        APP.write_bytes(original)
        # Restore program ELF as a courtesy, even when the extraction fails.
        log=RESULTS/'final_app_restore.log'
        try:
            execute(['make','-C','apps','-B','bin/camta_characterization'],log,env)
        except Exception as exc:
            print(f'WARNING: application rebuild after restoration failed: {exc}',file=sys.stderr)

if __name__=='__main__':
    try:
        main()
    except Exception as exc:
        print(f'FAIL: {exc}',file=sys.stderr)
        sys.exit(2)
