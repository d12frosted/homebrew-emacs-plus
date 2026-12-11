import argparse,json,os,subprocess,statistics
from pathlib import Path
parser=argparse.ArgumentParser()
parser.add_argument('--stock',required=True,help='Unpatched Emacs executable, same revision/configuration')
parser.add_argument('--patched',required=True,help='Patched Emacs executable')
parser.add_argument('--output',required=True,type=Path)
args=parser.parse_args()
here=Path(__file__).resolve().parent
root=args.output.resolve();root.mkdir(parents=True,exist_ok=True)
lib=here.parent
stock=args.stock
patched=args.patched
conditions={'stock-default':(stock,'default'),'stock-lisp':(stock,'letters32'),'patched-full':(patched,'contextual'),'patched-default':(patched,'default'),'patched-lisp':(patched,'letters32')}
rows=[]
keys=list(conditions)
for trial in range(3):
 for condition in keys[trial*2:]+keys[:trial*2]:
  app,mode=conditions[condition];out=root/f'{trial}-{condition}.json'
  env=dict(os.environ,AOC_MODE=mode,AOC_VARIANT=condition,AOC_LIMIT='4',AOC_STEPS='80',AOC_OUTPUT=str(out))
  with (root/f'{trial}-{condition}.log').open('w') as log:
   subprocess.run([app,'-Q','-L',str(lib),'-l',str(here/'benchmark.el')],env=env,stdout=log,stderr=log,check=True,timeout=60)
  d=json.loads(out.read_text());assert 'error' not in d,d
  for r in d['results']:
   assert r['operations']==r['redisplays'],r
   assert r['auto_composition'] is True,r
   rows.append(dict(r,condition=condition,trial=trial))
  print(trial,condition,'complete',flush=True)
summary=[]
for font in ('Fira Code','Monaspace Neon','Triplicate T4c'):
 for phase in ('first-display','scroll-first','scroll-repeat','edit'):
  for condition in conditions:
   rs=[r for r in rows if (r['font'],r['phase'],r['condition'])==(font,phase,condition)]
   vs=[r['ms']/r['operations'] for r in rs]
   summary.append(dict(font=font,phase=phase,condition=condition,median_ms=statistics.median(vs),min_ms=min(vs),max_ms=max(vs),median_gc_ms=statistics.median(r['gc_ms']/r['operations'] for r in rs)))
(root/'summary.json').write_text(json.dumps(summary,indent=2)+'\n')
