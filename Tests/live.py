"""macOS GUI integration checks. Run in a dedicated, idle test session only."""
import subprocess,sys,bench
from pathlib import Path
if __name__ == '__main__' and sys.argv[1:2] == ['--connect-release']:
    sys.argv.pop(1)
    app = Path.home()/'Applications/TypeDuo Connect.app'
    subprocess.run(['codesign','--verify','--all-architectures','--deep','--strict',
        '-R=anchor apple generic and identifier "app.typeduo.connect" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists',app],check=True)
    bench.root=Path.home()/'Library/Application Support/TypeDuoConnect'
    bench.exe=app/'Contents/MacOS/TypeDuoConnect'
from bench import *
import hashlib,os,sys
assert __debug__
d=Path(os.environ['LAB_DIR']).resolve()
probe=d/'Read'
def observe(*args):
    return json.loads(subprocess.check_output([probe,*args]))
def digest(s):return hashlib.sha256(s.encode()).hexdigest()
def ready():
    app=exe.parents[2];status=d/(uid()+'.status')
    subprocess.run(['open','-g','-n','-W','--stdout',status,app,'--args','--status'],check=True)
    x=json.loads(status.read_text())
    assert x['accessibility']=='yes' and x['state']=='enabled',x
def launch(app,url,background=False):
    subprocess.run(['open',*(['-g'] if background else []),'-a','Google Chrome' if app=='Chrome' else app,url],check=True)
def doc(app,body,bg=False,pre='',action='empty',anchor=None):
    file=root/'Documents'/('TDRun-'+secrets.token_hex(6)+'.txt')
    with file.open('x') as f:f.write(pre)
    with (d/'docs').open('a') as f:print(json.dumps([app,str(file),digest(pre),digest(pre.replace(anchor,body) if anchor else body)]),file=f)
    before=observe()
    launch(app,file,bg)
    expected=before['front'] if bg else {'TextEdit':'com.apple.TextEdit','CotEditor':'com.coteditor.CotEditor'}[app]
    for _ in range(25):
        time.sleep(.2)
        state=observe(app,file)
        if state.get('hash')==digest(pre) and state['front']==expected:break
    assert state.get('hash')==digest(pre) and state['front']==expected,state
    if bg:assert before['front']==state['front']
    a=dict(app=app,path=str(file),text=body,action=action,scope='background' if bg else 'front')
    if anchor:a['anchor']=anchor
    return file,state,a
def submit(c,tag,a):
    r,ms=c.call('verified_input',**a)
    print(json.dumps(dict(tag=tag,ms=ms,receipt=r)),flush=True)
    if r.get('id'):assert c.call('input_receipt',id=r['id'])[0]==r
    return r
def document(c,app,body,bg=False,pre='',action='empty',anchor=None):
    file,state,a=doc(app,body,bg,pre,action,anchor)
    r=submit(c,[app,len(body),bg,action],a)
    post=observe(app,file)
    assert all(state[k]==post[k] for k in ('front','clip','source'))
    refuse=pre and action=='empty' or anchor and pre.count(anchor)!=1
    want=pre if refuse else pre.replace(anchor,body) if anchor else body
    assert post.get('hash')==digest(want) and r['state']==('refused' if refuse else 'verified'),r
def web(c,app,engine,mode,bg=False):
    from Web.server import new,data
    tag=secrets.token_hex(5);url=new(tag,engine,mode)
    with (d/'urls').open('a') as f:print(app,url,file=f)
    previous=observe()['front']
    launch(app,url)
    time.sleep(1.8)
    assert observe()['front']=={'Chrome':'com.google.Chrome','Safari':'com.apple.Safari'}[app]
    if bg:
        # The user must already have an independent foreground application to restore.
        assert previous and previous!=observe()['front']
        subprocess.run(['open','-b',previous],check=True)
        time.sleep(.5)
    state=observe()
    body='京都'+('\n\n' if engine=='q' and app=='Chrome' else '\n' if app=='Safari' else ' · ')+'Blue'
    args=dict(app=app,url=url,text=body,style='mixed',bold='京都',italic='Blue',action='compose')
    if bg:args['scope']='background'
    elif mode in ('ok','strip','drop','stale'):args['verifySave']='reopen'
    r=submit(c,[app,engine,mode,bg,tag],args)
    time.sleep(.65)
    saved=data(tag)
    assert state==observe()
    if mode in ('filled','conflict','unknown','double','unarmed'):
        assert r['state']=='refused' and r['dispatched']=='0' and saved['writes']==0
        if mode=='unarmed':assert r['reason']=='atomicEditorRequired'
        return
    assert r['state']==r['format']=='verified' and int(r['paragraphs'])==1+body.count('\n')
    assert r['detected']==('quill-ui' if engine=='q' else 'prosemirror-ui')
    assert saved['reads']==(1 if bg else 2) and saved['writes']==saved['changes']==1 and r['commit']=='atomic-port'
    assert r.get('persistence')==(None if bg else 'reopened-match' if mode=='ok' else 'unconfirmed')
    model=saved['model']
    if mode=='drop':assert model is None
    elif mode=='stale':assert model==[{'insert':'旧稿\n'}]
    else:
        actual=[]
        if engine=='q':
            for part in model:
                attrs=part.get('attributes',{})
                actual.extend((c,attrs.get('bold',False),attrs.get('italic',False)) for c in part['insert'])
            assert actual.pop()==('\n',False,False)
        else:
            for i,p in enumerate(model['content']):
                if i:actual.append(('\n',False,False))
                for part in p.get('content',[]):
                    marks=[e['type'] for e in part.get('marks',[])]
                    actual.extend((c,'strong' in marks,'em' in marks) for c in part['text'])
        assert actual==[(s,mode=='ok' and s in '京都',mode=='ok' and s in 'Blue') for s in body]
if __name__=='__main__':
    ready()
    c=Client()
    try:
        for arg in sys.argv[1:]:
            if arg=='docs':
                for n in (100,1000,10000,30000):
                    document(c,'TextEdit',('Alpha 日本語 ABC '*n)[:n])
                document(c,'TextEdit','京都 서울 Café हिन्दी العربية 🧑‍💻 e\u0301')
                document(c,'TextEdit','unchanged',pre='keep')
                document(c,'TextEdit','X',pre='a-a',action='replace',anchor='a')
                document(c,'TextEdit','春',pre='One <season> Two',action='replace',anchor='<season>')
            elif arg=='background':document(c,'TextEdit','Background 验收',True)
            elif arg=='cot':document(c,'CotEditor','Evening · 你好')
            else:
                app,engine,mode,*opts=arg.split('-')
                web(c,app,engine,mode,bool(opts))
    finally:c.close()
