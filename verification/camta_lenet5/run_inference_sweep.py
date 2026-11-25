#!/usr/bin/env python3
"""Reproducible MQLeNet-5 inference sweep, no RTL changes.

Run from ara-camta root. Each selected metric requires its own RTL simulation
because Ara's testbench exposes an exit/tohost value, not arbitrary target memory.
Incremental result persistence + --resume prevents expensive repeat runs.
"""
import argparse
import csv
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TEST_DIR = ROOT / 'verification/camta_lenet5'
OUT = TEST_DIR / 'results/inference_sweep'
OUT.mkdir(parents=True, exist_ok=True)
TOHOST = re.compile(r'Core Test \*\*\* (?:FAILED|SUCCESS) \*\*\* \(tohost = (\d+)\)')
METRICS = {'accuracy': 0, 'total': 1, 'tanh': 2, 'exp': 3, 'cfg': 4, 'exec': 5, 'diagnostic': 6}
APP = {'sw': 'camta_lenet5_sweep_sw', 'arch0': 'camta_lenet5_sweep_hw', 'arch1': 'camta_lenet5_sweep_hw'}


def run(cmd, filename, env=None, allow_failure=False):
    print('[run]', filename.stem, ' '.join(map(str, cmd)), flush=True)
    with filename.open('w') as f:
        p = subprocess.run(cmd, cwd=ROOT, env=env, stdout=f, stderr=subprocess.STDOUT)
    if p.returncode and not allow_failure:
        raise RuntimeError(f'Command failed (rc={p.returncode}): {cmd}. Read {filename}')
    return filename.read_text(errors='replace')


def save(rows, metadata):
    dst = OUT / 'inference_sweep.json'
    dst.write_text(json.dumps({'metadata': metadata, 'results': rows}, indent=2) + '\n')
    with (OUT / 'inference_sweep.csv').open('w', newline='') as f:
        writer = csv.DictWriter(f, fieldnames=['samples', 'backend', 'metric', 'value', 'unit', 'host_correct', 'host_accuracy_pct', 'log'])
        writer.writeheader()
        writer.writerows(rows)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--samples', nargs='+', type=int, default=[1,10], help='1..100; e.g. --samples 1 10 100')
    ap.add_argument('--backends', nargs='+', choices=tuple(APP), default=['sw', 'arch0', 'arch1'])
    ap.add_argument('--metrics', nargs='+', choices=tuple(METRICS), default=['accuracy'],
                    help='To profile, use --metrics accuracy total tanh exp cfg exec (cfg/exec CAMTA only)')
    ap.add_argument('--resume', action='store_true', help='Reuse already completed rows with same settings')
    args = ap.parse_args()
    if any(n < 1 or n > 100 for n in args.samples):
        ap.error('export_fixed_assets.py currently supports 1..100 images; 10000 requires a different dataset strategy')

    env = os.environ.copy()
    env['PATH'] = str(ROOT/'install/verilator/bin') + os.pathsep + env.get('PATH','')
    # Group runs by backend to avoid unnecessary hardware rebuilds.
    metadata = {'sample_counts': args.samples, 'backends': args.backends, 'metrics': args.metrics,
                'architecture': '4 lanes, VLEN=4096', 'fixed_format': 'Q6.10 network, CAMTA Q5.11',
                'accuracy_note': 'Counts correct predictions; NOT proof of elementwise layer equivalence',
                'cycle_note': 'Average per-image rdcycle measurements; per-metric recompilation and simulation',
                'rtl_changes': False}
    store = OUT / 'inference_sweep.json'
    old = json.loads(store.read_text()) if args.resume and store.exists() else {}
    rows = old.get('results', [])
    existing = {(r['samples'], r['backend'], r['metric']) for r in rows}

    for samples in args.samples:
        run([sys.executable, 'verification/camta_lenet5/export_fixed_assets.py', '--samples', str(samples)],
            OUT / f'export_{samples}.log')
        for backend in args.backends:
            app = APP[backend]
            appdir = ROOT / 'apps' / app
            shutil.copyfile(ROOT/'apps/camta_lenet5_fixed/generated.h', appdir/'generated.h')
            (appdir/'report_mode.h').write_text('#pragma once\n#define LENET_REPORT_MODE 0\n')
            # Always verify numeric host behavior on this sample set before hardware simulation.
            hostexe = OUT / f'host_{backend}_{samples}'
            run(['cc', '-O2', '-std=c11', '-I'+str(appdir), str(appdir/'main.c'), '-o', str(hostexe)],
                OUT / f'host_build_{backend}_{samples}.log')
            host_log = run([str(hostexe)], OUT / f'host_run_{backend}_{samples}.log', allow_failure=True)
            pairs = re.findall(r'^sample (\d+): expected=(\d+) predicted=(\d+)$', host_log, re.M)
            if len(pairs) != samples or any(int(index) != i for i, (index, _, _) in enumerate(pairs)):
                raise RuntimeError(f'Host reference produced invalid prediction count for {backend} n={samples}')
            correct = sum(pred == label for _, label, pred in pairs)
            pct = round(100.0 * correct / samples, 4)
            print(f'[host] {backend} n={samples}: {correct}/{samples} ({pct:.2f}%)', flush=True)
            if backend != 'sw':
                arch = '0' if backend == 'arch0' else '1'
                hwlog = run(['make', '-C', 'hardware', '-B', 'verilate', 'camta_parallel='+arch],
                            OUT / f'verilate_{backend}_{samples}.log', env=env)
                detected = '--define CAMTA_FOUR_WAY=1' in hwlog
                if detected != (arch == '1'):
                    raise RuntimeError(f'Hardware build variant mismatch for {backend}')
                print(f'[variant] {backend}: CAMTA_FOUR_WAY={int(detected)}', flush=True)
            for metric in args.metrics:
                if backend == 'sw' and metric in ('cfg','exec'):
                    continue
                key = samples, backend, metric
                if args.resume and key in existing:
                    print('[skip] already measured', key, flush=True)
                    continue
                # Make -B ensures report_mode.h change is reflected in target binary.
                (appdir/'report_mode.h').write_text(f'#pragma once\n#define LENET_REPORT_MODE {METRICS[metric]}\n')
                run(['make', '-C', 'apps', '-B', 'bin/'+app],
                    OUT / f'build_{backend}_{samples}_{metric}.log', env=env)
                simlog = OUT / f'sim_{backend}_{samples}_{metric}.log'
                stxt = run(['make', '-C', 'hardware', 'simv', 'app='+app], simlog,
                           env=env, allow_failure=True)
                matches = TOHOST.findall(stxt)
                if len(matches) != 1:
                    raise RuntimeError(f'{backend} n={samples} {metric}: unexpected tohost {matches}; inspect {simlog}')
                raw = int(matches[0])
                value = raw - 1
                if value < 0 or value == 0x7ffffffd:
                    raise RuntimeError(f'Invalid/saturated counter {value} for {backend}/{metric}')
                if metric == 'accuracy' and value != correct:
                    raise RuntimeError(f'Accuracy mismatch for {backend} n={samples}: Ara={value}, host={correct}. Inspect {simlog}')
                if metric == 'diagnostic':
                    finished = value
                    print(f'[diagnostic] {backend} N={samples}: finished={finished}/{samples}', flush=True)
                    if finished != samples:
                        raise RuntimeError(f'Incomplete execution: finished={finished}, requested={samples}')
                unit = ('packed_finished_and_mismatch_bitmap' if metric == 'diagnostic'
                        else 'correct_images' if metric == 'accuracy' else 'average_cycles_per_image')
                print(f'[result] {backend} N={samples} {metric}={value} {unit}', flush=True)
                rows.append(dict(samples=samples, backend=backend, metric=metric, value=value,
                                 unit=unit, host_correct=correct, host_accuracy_pct=pct,
                                 log=str(simlog.relative_to(ROOT))))
                existing.add(key)
                save(rows, metadata)
    save(rows, metadata)
    print('PASS: sweep completed; see', store)

if __name__ == '__main__':
    try:
        main()
    except Exception as e:
        print('STOP:', e, file=sys.stderr)
        sys.exit(2)
