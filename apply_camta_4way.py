#!/usr/bin/env python3
"""Apply CAMTA 4-way patch safely from repository root; preserve the serial baseline."""
from pathlib import Path
import os, re, subprocess, sys
root=Path.cwd()
patch=Path(__file__).with_name('camta_4way_complete.patch')

def cmd(*args):
    return subprocess.run(args,cwd=root,text=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE)

branch=cmd('git','branch','--show-current')
head=cmd('git','rev-parse','--short=8','HEAD')
if branch.returncode or branch.stdout.strip()!='experiment/camta-4way':
    sys.exit('ERROR: Switch to experiment/camta-4way before applying.')
if head.returncode or head.stdout.strip()!='8f33c728':
    sys.exit('ERROR: HEAD differs from the verified 8f33c728 baseline.')
if not patch.is_file():
    sys.exit('ERROR: Put this script and camta_4way_complete.patch in the same folder.')
status=cmd('git','status','--porcelain','--untracked-files=no')
if status.stdout.strip():
    sys.exit('ERROR: Tracked files have local changes; stash or commit those changes first.')
check=cmd('git','apply','--check',str(patch))
if check.returncode:
    sys.exit('ERROR: Patch cannot apply cleanly:\n'+check.stderr)
# Manifest is intentionally not included in the handoff archive; discover it locally.
candidates=[root/'Bender.yml',root/'hardware/Bender.yml']
candidates.extend((root/'hardware').glob('**/Bender.yml'))
manifest=None
for candidate in dict.fromkeys(candidates):
    if candidate.is_file() and 'camta_lane64_buffered.sv' in candidate.read_text():
        manifest=candidate
        break
if manifest is None:
    sys.exit('ERROR: Cannot find the Bender manifest listing camta_lane64_buffered.sv. No changes made.')
s=manifest.read_text()
if 'camta_lane64_parallel.sv' in s:
    sys.exit('ERROR: Parallel source already exists in Bender manifest; no changes made.')
lines=s.splitlines(keepends=True)
locations=[i for i,line in enumerate(lines) if 'camta_lane64_buffered.sv' in line and not line.lstrip().startswith('#')]
if len(locations)!=1:
    sys.exit('ERROR: Expected exactly one CAMTA buffered source entry; no changes made.')
line=lines[locations[0]]
if not re.search(r'camta_lane64_buffered\.sv',line):
    sys.exit('ERROR: Manifest formatting unexpected.')
new_line=line.replace('camta_lane64_buffered.sv','camta_lane64_parallel.sv')
res=cmd('git','apply',str(patch))
if res.returncode:
    sys.exit('ERROR: git apply failed: '+res.stderr)
lines.insert(locations[0]+1,new_line)
manifest.write_text(''.join(lines))
print('Applied complete CAMTA four-way patch, added source to',manifest.relative_to(root))
print('Existing serial implementation remains the default; -DCAMTA_FOUR_WAY enables four cores.')
print('Run: bash verification/camta_parallel/run.sh')
