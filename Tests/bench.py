"""Run the installed stdio server. Only new generated drafts, no clipboard."""
import json,secrets,subprocess,sys,time,uuid
from pathlib import Path
assert __debug__
root=Path.home()/"Library/Application Support/TypeDuoAgentBeta"
exe=Path.home()/"Applications/TypeDuo Agent Beta.app/Contents/MacOS/TypeDuoBeta"
if __name__=='__main__' and sys.argv[1:]:
    if sys.argv[1:] not in (['--connect-lab'],['--connect-release']):
        raise SystemExit('Usage: bench.py [--connect-lab | --connect-release]')
    lab=sys.argv[1]=='--connect-lab'
    root=Path.home()/"Library/Application Support"/("TypeDuoConnectLab" if lab else "TypeDuoConnect")
    app=Path.home()/"Applications"/("TypeDuo Connect Lab.app" if lab else "TypeDuo Connect.app")
    if not lab:
        subprocess.run(['codesign','--verify','--deep','--strict','--all-architectures',
                        '-R=anchor apple generic and identifier "app.typeduo.connect" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists',app],check=True)
        subprocess.run(['spctl','--assess','--type','execute',app],check=True)
    exe=app/"Contents/MacOS/TypeDuoConnect"
def uid():return str(uuid.uuid4()).upper()
class Client:
    def __init__(self):
        self.p=subprocess.Popen([exe,'--mcp'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
        self.seq=0
        r=self.rpc('initialize',dict(protocolVersion='2025-11-25',clientInfo=dict(name='input-benchmark',version='1.0'),capabilities={}))
        assert r['protocolVersion']=='2025-11-25'
        self.send(dict(jsonrpc='2.0',method='notifications/initialized'))
        self.catalog=self.rpc('tools/list',{})['tools']
        assert {t['name'] for t in self.catalog}=={'input_receipt','verified_input','create_practice'}
    def send(self,req):
        self.p.stdin.write(json.dumps(req,ensure_ascii=False)+'\n');self.p.stdin.flush()
    def rpc(self,method,args):
        self.seq+=1
        self.send(dict(jsonrpc='2.0',id=self.seq,method=method,params=args))
        r=json.loads(self.p.stdout.readline())
        assert r['id']==self.seq and 'error' not in r,r
        return r['result']
    def call(self,tool,**args):
        t=time.monotonic_ns()
        r=self.rpc('tools/call',dict(name=tool,arguments=args))
        x=json.loads(r['content'][0]['text'])
        assert r['isError']==(x['state']!='verified')
        return x,round((time.monotonic_ns()-t)/1e6,2)
    def close(self):
        self.p.stdin.close();assert self.p.wait(timeout=5)==0

def negatives(c):
    args=dict(app='TextEdit',action='empty',text='Synthetic',name='invalid.txt')
    for change in [dict(device='other'),dict(scope='anywhere'),dict(action='replace'),
                   dict(app='Terminal'),dict(name='../doc.txt'),dict(text=''),dict(text='X'*65537),
                   dict(text='A\0B'),dict(id='bad'),dict(app='Practice'),dict(send='yes'),
                   dict(device='paired',action='end'),dict(device='paired',scope='background')]:
        r,_=c.call('verified_input',**dict(args,**change))
        assert r['state']=='refused' and r['dispatched']=='0' and 'id' not in r,r
    form=dict(app='Chrome',action='compose',text='A B',style='mixed',bold='A',url='https://example.org/')
    for change in [dict(url='http://example.org'),dict(url='https://a:b@example.org/'),dict(url='https://example.org/?token=x'),dict(url='https://example.org/#token'),
                   dict(style='invalid'),dict(italic='A'),dict(bold='absent'),dict(device='paired'),
                   dict(verifySave='reopen',scope='background')]:
        r,_=c.call('verified_input',**dict(form,**change))
        assert r['state']=='refused' and 'id' not in r
    for name in ('..','../X.rtf','X/1.rtf','x.rtf\n','x.txt'):
        r,_=c.call('create_practice',name=name,text='X')
        assert r['state']=='refused' and 'id' not in r
    assert c.call('input_receipt',id=uid())[0]['state']=='unknown'
    return 28

def practice(c):
    cases=['京都の春 · 서울 Café München','繁體中文 · العربية · עברית','São Paulo · हिन्दी 🌏','组合 e\u0301 · 🧑‍💻']
    for n in [100,1000,10000,30000]:
        cases.extend([('Alpha 日本語 ABC '*n)[:n]]*3)
    run=secrets.token_hex(5)
    for i,body in enumerate(cases):
        a=dict(name=f'Bench-{run}-{i}.rtf',text=body,id=uid())
        if i==0:a.update(bold='京都',italic='Café')
        result,ms=c.call('create_practice',**a)
        assert c.call('input_receipt',id=a['id'])[0]==result
        f=root/'Practice'/a['name']
        ok=result['state']=='verified' and result['format']=='verified'
        if ok:
            stat=f.stat()
            raw=subprocess.check_output(['/usr/bin/textutil','-convert','txt','-stdout',f])
            assert raw==body.encode() and stat.st_nlink==1 and stat.st_mode&0o077==0
            if i==0:
                replay,_=c.call('create_practice',**a)
                assert replay==result and f.stat().st_mtime_ns==stat.st_mtime_ns
                reject,_=c.call('create_practice',**dict(a,text='changed word',bold='changed',italic='word'))
                assert reject['state']=='refused'
                again,_=c.call('create_practice',**dict(a,id=uid()))
                assert again['state']=='refused' and stat.st_mtime_ns==f.stat().st_mtime_ns
            assert body.encode() not in (root/'Receipts'/a['id']).read_bytes()
        yield dict(i=i,n=len(body),ms=ms,result=result,match=ok)

if __name__=='__main__':
    c=Client()
    try:
        count=negatives(c);print('negative',count,flush=True)
        rows=[]
        for row in practice(c):
            print(json.dumps(row),flush=True);rows.append(row)
        assert len(rows)==16 and all(r['match'] for r in rows)
    finally:c.close()
