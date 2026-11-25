#!/usr/bin/env python3
"""MQLeNet-5 software-only CAMTA hook; validates host first, optionally runs RTL.
No files are changed under hardware/, and no RTL source is touched.
"""
from pathlib import Path
import argparse, json, os, re, shutil, subprocess, sys
ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'verification/camta_lenet5/results';OUT.mkdir(parents=True,exist_ok=True)
APP=ROOT/'apps/camta_lenet5_hw'; APP.mkdir(parents=True,exist_ok=True)
SRC=ROOT/'apps/camta_lenet5_fixed'
TOHOST=re.compile(r'Core Test \*\*\* (?:FAILED|SUCCESS) \*\*\* \(tohost = (\d+)\)')
def run(args,name,env=None,allow_failure=False):
  log=OUT/(name+'.log')
  with log.open('w') as f: p=subprocess.run(args,cwd=ROOT,env=env,stdout=f,stderr=subprocess.STDOUT)
  print(f'[{name}] rc={p.returncode} log={log}',flush=True)
  if p.returncode and not allow_failure:raise RuntimeError('Command failed. Inspect '+str(log))
  return log

def main():
  ap=argparse.ArgumentParser()
  ap.add_argument('--samples',type=int,default=1,help='1 to 100; Verilator can be slow')
  ap.add_argument('--simulate',action='store_true',help='Run Verilator after host gate')
  ap.add_argument('--arch',choices=['0','1'],default='0',help='CAMTA engines/lane: 0=1 engine, 1=4 engines')
  a=ap.parse_args()
  if not 1<=a.samples<=100:ap.error('samples must be 1..100')
  env=os.environ.copy();env['PATH']=str(ROOT/'install/verilator/bin')+os.pathsep+env.get('PATH','')
  run([sys.executable,'verification/camta_lenet5/export_fixed_assets.py','--samples',str(a.samples)],'camta_hw_export')
  shutil.copyfile(SRC/'generated.h', APP/'generated.h')
  # Confirm the previously passing numerical software implementation still works.
  run(['cc','-O2','-std=c11','-I'+str(SRC),str(SRC/'main.c'),'-o','/tmp/lenet5_camta_hw_reference'],'camta_hw_host_build')
  hostlog=run(['/tmp/lenet5_camta_hw_reference'],'camta_hw_host_predictions')
  txt=hostlog.read_text(errors='replace')
  pred=[int(z) for z in re.findall(r'^sample \d+: expected=\d+ predicted=(\d+)$',txt,re.M)]
  labels=json.loads((ROOT/'verification/camta_lenet5/fixed_asset_manifest.json').read_text())['labels']
  if pred!=labels:raise RuntimeError(f'Host gate FAILED: predicted {pred}, labels {labels}')
  print(f'[host gate] PASS: {len(pred)}/{a.samples} images, predictions {pred}',flush=True)
  if not a.simulate:
    print('[next] Run with --simulate --arch 0 to execute actual CAMTA on Ara2');return
  run(['make','-C','hardware','-B','verilate','camta_parallel='+a.arch],f'camta_hw_arch{a.arch}_verilate',env)
  vlog=(OUT/f'camta_hw_arch{a.arch}_verilate.log').read_text(errors='replace')
  defined='--define CAMTA_FOUR_WAY=1' in vlog
  if defined!=(a.arch=='1'):raise RuntimeError('Verilator variant mismatch; refusing comparison')
  print(f'[variant] arch_{a.arch}: CAMTA_FOUR_WAY={int(defined)}',flush=True)
  run(['make','-C','apps','-B','bin/camta_lenet5_hw'],f'camta_hw_arch{a.arch}_build',env)
  log=run(['make','-C','hardware','simv','app=camta_lenet5_hw'],f'camta_hw_arch{a.arch}_sim',env,allow_failure=True)
  got=TOHOST.findall(log.read_text(errors='replace'))
  if len(got)!=1:raise RuntimeError(f'No unique tohost marker: {got}')
  correct=int(got[0])-1
  print(f'[Ara2 CAMTA] {correct}/{a.samples} correct (tohost={got[0]})',flush=True)
  if correct!=a.samples:raise RuntimeError('CAMTA inference accuracy mismatch: inspect sim, do NOT change RTL')
  print('PASS: CAMTA hardware executed in full LeNet-5 inference (classification gate only).')
if __name__=='__main__':
  try:main()
  except Exception as e:print('FAIL:',e,file=sys.stderr);sys.exit(2)
