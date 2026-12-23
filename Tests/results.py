"""Generate a public aggregate and rows, without paths, user data or IDs."""
import csv,json,statistics,sys
from pathlib import Path
if not __debug__:raise RuntimeError("Assertions required")
rows=[]
with open(sys.argv[1]) as f:
    for line in f:
        n,rep,mode,ms=line.split()
        assert mode in ('character','batch') and int(rep) in (0,1,2)
        rows.append((mode,int(n),int(rep)+1,float(ms)))
with open(sys.argv[2]) as f:
    assert f.readline().strip()=='negative 28'
    trials=[json.loads(line) for line in f]
    assert len(trials)==16 and all(t['match'] and t['result']['format']==t['result']['state']=='verified' for t in trials)
    for i,t in enumerate(trials[4:]):
        rows.append(('practice_mcp',t['n'],1+i%3,float(t['ms'])))
assert len(rows)==36
with Path(sys.argv[3]).open('x') as f:
    w=csv.writer(f,lineterminator='\n');w.writerow(['method','characters','run','milliseconds'])
    for name,n,rep,v in rows:w.writerow([name,n,rep,round(v,6)])
for n in (100,1000,10000,30000):
    values=[]
    for method in ('character','batch','practice_mcp'):
        x=[ms for mode,size,rep,ms in rows if mode==method and n==size]
        assert len(x)==3 and min(x)>0
        values.append(f'{statistics.median(x):.3f}')
    print('|',n,'|',' | '.join(values),'|')
