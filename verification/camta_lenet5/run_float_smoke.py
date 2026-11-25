#!/usr/bin/env python3
"""Ara2 first gate: run FLOAT32 port and report accuracy, no RTL edits."""
from pathlib import Path
import os,re,subprocess,json,sys
ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'verification/camta_lenet5/results'
OUT.mkdir(exist_ok=True,parents=True)
ENV=os.environ.copy();ENV['PATH']=str(ROOT/'install/verilator/bin')+os.pathsep+ENV.get('PATH','')

def cmd(args,name):
  log=OUT/(name+'.log')
  with log.open('w') as f:
    p=subprocess.run(args,cwd=ROOT,env=ENV,stdout=f,stderr=subprocess.STDOUT)
  print(f'[run] {name}: rc={p.returncode}, log={log}')
  return log,p.returncode

def main():
  path=ROOT/'verification/camta_lenet5/export_manifest.json'
  if not path.exists(): sys.exit('Run export_assets.py first')
  manifest=json.loads(path.read_text()); n=manifest['samples']
  log,rc=cmd(['make','-C','apps','-B','bin/camta_lenet5'],'float_build')
  if rc: sys.exit(f'Build failed; inspect {log} (possibly needs app registration or libm)')
  log,rc=cmd(['make','-C','hardware','simv','app=camta_lenet5'],'float_sim')
  matches=re.findall(r'Core Test \*\*\* (?:FAILED|SUCCESS) \*\*\* \(tohost = (\d+)\)',log.read_text(errors='replace'))
  if len(matches)!=1: sys.exit(f'Cannot extract tohost result; inspect {log}')
  score=int(matches[0])-1
  if not 0<=score<=n: sys.exit(f'Unexpected score {score}; inspect {log}')
  report={'stage':'float32 topology smoke only, not Q6.10, not CAMTA','correct':score,'samples':n,'accuracy_percent':100*score/n,
          'caveat':'OIHW conv and output-major dense layouts are currently hypotheses; validate with reference accuracy.'}
  (OUT/'float_smoke.json').write_text(json.dumps(report,indent=2)+'\n')
  print(f'[result] {score}/{n} correct ({100*score/n:.2f}%). This is NOT a CAMTA result.')
  print('[next] Only after baseline accuracy is validated: implement exact Q6.10 numerical kernels and CAMTA nonlinear backends.')
if __name__=='__main__':main()
