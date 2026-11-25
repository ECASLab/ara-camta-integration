#!/usr/bin/env python3
"""Host gate followed by OPTIONAL Ara2 Verilator smoke; never modify RTL."""
from pathlib import Path
import argparse,subprocess,os,re,json,sys
ROOT=Path(__file__).resolve().parents[2]
RESULTS=ROOT/'verification/camta_lenet5/results';RESULTS.mkdir(parents=True,exist_ok=True)
app='camta_lenet5_fixed'
def cmd(args,log):
    with log.open('w') as f:p=subprocess.run(args,cwd=ROOT,stdout=f,stderr=subprocess.STDOUT)
    print(f'[{log.stem}] rc={p.returncode} log={log}',flush=True);return p.returncode
def main():
    p=argparse.ArgumentParser();p.add_argument('--samples',type=int,default=10);p.add_argument('--simulate',action='store_true',help='Run slow Verilator only after host accuracy gate');a=p.parse_args()
    if cmd([sys.executable,'verification/camta_lenet5/export_fixed_assets.py','--samples',str(a.samples)],RESULTS/'fixed_export.log'):sys.exit('Failed export')
    if cmd(['cc','-O2','-std=c11','-Wall','-Wextra','-Werror','-Iapps/'+app,'apps/'+app+'/main.c','-o','/tmp/mqlenet5_ara_fixed_host'],RESULTS/'fixed_host_build.log'):sys.exit('Failed host build')
    rc=cmd(['/tmp/mqlenet5_ara_fixed_host'],RESULTS/'fixed_host_run.log')
    text=(RESULTS/'fixed_host_run.log').read_text(errors='replace')
    preds=[int(x) for x in re.findall(r'^sample \d+: expected=\d+ predicted=(\d+)$',text,re.M)]
    labels=json.loads((ROOT/'verification/camta_lenet5/fixed_asset_manifest.json').read_text())['labels']
    print('Host predictions:',preds,'\nReference labels:',labels,flush=True)
    if len(preds)!=a.samples or rc or preds!=labels:sys.exit('STOP: host numerical port differs from expected labels; do not simulate')
    print(f'PASS host port: {a.samples}/{a.samples} correct. NOTE: classification, not bit-exact layer equivalence.',flush=True)
    if not a.simulate:
        print('Ara2 simulation not launched. Use --simulate after approving host gate.');return
    env=os.environ.copy();env['PATH']=str(ROOT/'install/verilator/bin')+os.pathsep+env['PATH']
    def simcmd(args,log):
        with log.open('w') as f: pr=subprocess.run(args,cwd=ROOT,env=env,stdout=f,stderr=subprocess.STDOUT)
        print(f'[{log.stem}] rc={pr.returncode} log={log}',flush=True);return pr.returncode
    if simcmd(['make','-C','apps','-B','bin/'+app],RESULTS/'fixed_ara_build.log'):sys.exit('Failed Ara compile. Check app registration and compiler errors.')
    simcmd(['make','-C','hardware','simv','app='+app],RESULTS/'fixed_ara_sim.log')
    s=(RESULTS/'fixed_ara_sim.log').read_text(errors='replace')
    m=re.findall(r'Core Test \*\*\* (?:FAILED|SUCCESS) \*\*\* \(tohost = (\d+)\)',s)
    if len(m)!=1:sys.exit('Cannot parse tohost')
    val=int(m[0])-1
    print(f'Ara2 fixed software port: {val}/{a.samples} correct; see simulation log')
    if val!=a.samples:sys.exit('FAIL: Ara predictions differ. Stop before CAMTA integration.')
    print('PASS Ara2 software port. CAMTA hardware execution is NOT part of this stage.')
if __name__=='__main__':main()
