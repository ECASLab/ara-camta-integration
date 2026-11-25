#!/usr/bin/env python3
"""Run performance and result-fingerprint A/B checks for original Alveo profiles.

This runner rebuilds arch_0 and arch_1 distinctly, extracts cycles and hashes
from the existing bare-metal application using the Ara tohost ABI, and restores
the pristine application source even on failure. No RTL changes.
"""
from pathlib import Path
import csv
import json
import os
import re
import subprocess
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'apps/camta_alveo_perf/main.c'
OUT = ROOT / 'verification/camta_alveo_perf/results'
MARKER = '  return 0;\n}'
PAT = re.compile(r'Core Test \*\*\* (?:FAILED|SUCCESS) \*\*\* \(tohost = (\d+)\)')
FNS = ['gelu', 'tanh', 'sigmoid', 'swish', 'exp']
VLS = [16, 64, 128, 256]
ENV = os.environ.copy()
ENV['PATH'] = str(ROOT / 'install/verilator/bin') + os.pathsep + ENV.get('PATH', '')


def call(argv, tag, expected_zero=True):
    log = OUT / f'{tag}.log'
    with log.open('w') as fp:
        p = subprocess.run(argv, cwd=ROOT, env=ENV, stdout=fp, stderr=subprocess.STDOUT)
    if expected_zero and p.returncode:
        raise RuntimeError(f'Failed ({p.returncode}): {argv}; see {log}')
    return log


def sim(tag, expected_zero=True):
    log = call(['make', '-C', 'hardware', 'simv', 'app=camta_alveo_perf'],
               tag, expected_zero=expected_zero)
    matches = PAT.findall(log.read_text(errors='replace'))
    if len(matches) != 1:
        raise RuntimeError(f'Expected exactly one tohost record in {log}, got {matches}')
    return int(matches[0])


def build_application(tag):
    call(['make', '-C', 'apps', '-B', 'bin/camta_alveo_perf'], tag)


def extract(source, arch, f, name, k, vl, field):
    # Cast hashes to unsigned 32-bit, preserving the 1..2^31 range used in main.c.
    expr = f'(uint32_t){field}[{f}][{k}]'
    SRC.write_text(source.replace(MARKER, f'  return (int)({expr});\n}}', 1))
    tag = f'arch_{arch}_{name}_{vl}_{field}'
    build_application(f'{tag}_app')
    val = sim(f'{tag}_sim', expected_zero=False)
    if field == 'camta_cycles' and not 0 < val < 1_000_000:
        raise RuntimeError(f'Unexpected cycle count {val} for {name} VL={vl} arch_{arch}')
    if field == 'result_hash' and not 0 < val <= 0x80000000:
        raise RuntimeError(f'Unexpected output hash {val} for {name} VL={vl} arch_{arch}')
    return val


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    original = SRC.read_bytes()
    source = original.decode('utf-8')
    if source.count(MARKER) != 1:
        raise RuntimeError('Application source is not pristine; aborting')
    if 'result_hash[f][k]=' not in source or 'camta_cycles[f][k]=' not in source:
        raise RuntimeError('Expected measurement arrays missing in main.c')

    results = {
        'timestamp_utc': datetime.now(timezone.utc).isoformat(),
        'workload': 'Original Alveo rank-1 profiles, Q5.11',
        'timed_region': 'vsetvli + vle16.v + VCAMTA + vse16.v + fence; CFG excluded',
        'simulation': 'Ara2 Verilator, VLEN=4096, 4 lanes',
        'verification': 'Nonzero FNV-derived output hashes over all VL outputs, exact A/B comparison',
        'limitations': 'Matching hashes are not a mathematical oracle; no matched RVV baseline',
        'architectures': {},
    }
    try:
        for arch in (0, 1):
            print(f'[build] arch_{arch} (forced Verilator rebuild)', flush=True)
            SRC.write_bytes(original)
            build_log = call(['make', '-C', 'hardware', '-B', 'verilate',
                              f'camta_parallel={arch}'], f'arch_{arch}_verilate')
            build_text = build_log.read_text(errors='replace')
            bender_lines = [line for line in build_text.splitlines()
                            if 'bender script flist-plus' in line and 'CAMTA_FOUR_WAY' in line or
                            ('bender script flist-plus' in line and '--define NR_LANES=' in line)]
            if not bender_lines:
                raise RuntimeError(f'Cannot verify architecture define in {build_log}')
            four_way = '--define CAMTA_FOUR_WAY=1' in bender_lines[0]
            if four_way != bool(arch):
                raise RuntimeError(f'Wrong hardware variant for arch_{arch}; see {build_log}')
            print(f'[variant] arch_{arch}: CAMTA_FOUR_WAY={int(four_way)}', flush=True)

            build_application(f'arch_{arch}_app')
            if sim(f'arch_{arch}_smoke') != 0:
                raise RuntimeError(f'arch_{arch} smoke did not return 0')
            print(f'[smoke] arch_{arch}: PASS', flush=True)

            entry = {}
            for f, name in enumerate(FNS):
                entry[name] = {}
                for k, vl in enumerate(VLS):
                    cycles = extract(source, arch, f, name, k, vl, 'camta_cycles')
                    hash_value = extract(source, arch, f, name, k, vl, 'result_hash')
                    entry[name][str(vl)] = {
                        'cycles': cycles,
                        'cycles_per_element': cycles / vl,
                        'result_hash': hash_value,
                    }
                    print(f'[arch_{arch}] {name:8s} VL={vl:3d}: '
                          f'{cycles:4d} cycles, hash=0x{hash_value:08x}', flush=True)
            results['architectures'][f'arch_{arch}'] = entry

        rows = []
        for name in FNS:
            for vl in VLS:
                a = results['architectures']['arch_0'][name][str(vl)]
                b = results['architectures']['arch_1'][name][str(vl)]
                if a['result_hash'] != b['result_hash']:
                    raise RuntimeError(f'A/B output mismatch for {name} VL={vl}: '
                                       f'{a["result_hash"]:#x} != {b["result_hash"]:#x}')
                speed = a['cycles'] / b['cycles']
                rows.append({
                    'function': name, 'VL': vl,
                    'arch_0_cycles': a['cycles'], 'arch_1_cycles': b['cycles'],
                    'speedup_arch0_over_arch1': round(speed, 6),
                    'cycle_reduction_pct': round(100 * (a['cycles'] - b['cycles']) / a['cycles'], 4),
                    'arch_0_hash': f'0x{a["result_hash"]:08x}',
                    'arch_1_hash': f'0x{b["result_hash"]:08x}',
                    'hash_match': True,
                })
                print(f'[compare] {name:8s} VL={vl:3d}: {speed:.3f}x, HASH PASS', flush=True)

        results['comparison'] = rows
        results['hash_match_all'] = True
        (OUT / 'performance.json').write_text(json.dumps(results, indent=2) + '\n')
        with (OUT / 'performance.csv').open('w', newline='') as fp:
            writer = csv.DictWriter(fp, fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)
        print(f'PASS: 20/20 output hashes matched; {OUT}/performance.json', flush=True)
    finally:
        SRC.write_bytes(original)
        build_application('restored_app_build')


if __name__ == '__main__':
    main()
