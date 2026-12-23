"""Check an installed Lab release using its own isolated profiles. No login or daily config."""
import os, subprocess, json, sys, tempfile, shutil, signal, plistlib, secrets
from pathlib import Path
assert __debug__
os.umask(0o077)
home=Path.home()
app=home/'Applications/TypeDuo Connect Lab.app'
root=home/'Library/Application Support/TypeDuoConnectLab'
profiles=root/'Profiles'
plugin=root/'Marketplace/plugins/typeduo-input'
binary=app/'Contents/MacOS/TypeDuoConnect'
tools={'verified_input','create_practice','input_receipt'}
expected={'command':str(binary),'args':['--mcp']}
info=plistlib.loads((app/'Contents/Info.plist').read_bytes())
assert info['CFBundleIdentifier']=='app.typeduo.connect.lab'
assert profiles.resolve()==profiles and root.stat().st_mode & 0o077 == 0
assert json.loads((plugin/'.mcp.json').read_bytes())=={'mcpServers':{'typeduo_input':expected}}
subprocess.run(['codesign','--verify','--strict','--all-architectures',app],check=True)
env=dict(HOME=str(profiles),CODEX_HOME=str(profiles/'codex'),CLAUDE_CONFIG_DIR=str(profiles/'claude'),
         PATH='/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin',DISABLE_AUTOUPDATER='1',
         DISABLE_TELEMETRY='1',CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC='1')
def cache(which):
    dest=profiles/which/'plugins/cache/typeduo-lab/typeduo-input'/info.get('PluginVersion',info['AgentVersion'])
    def tree(path):
        assert path.is_dir() and path.resolve()==path
        return {str(f.relative_to(path)):f.read_bytes() for f in path.rglob('*') if f.is_file()}
    assert tree(plugin)==tree(dest)
    print(which,'matching cache')
def codex(cli,work):
    cache('codex')
    p=subprocess.Popen([cli,'app-server'],cwd=work,env=env,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True)
    def rpc(i,method,args):
        packet=dict(jsonrpc='2.0',method=method,params=args)
        if i:packet['id']=i
        print(json.dumps(packet),file=p.stdin,flush=True)
        if i:
            for line in p.stdout:
                msg=json.loads(line)
                if msg.get('id')==i:
                    assert 'result' in msg,msg.get('error',{}).get('code')
                    return msg['result']['data'] if 'data' in msg['result'] else msg['result']
            raise RuntimeError('Codex server stopped')
    def expired(*args):raise TimeoutError()
    signal.signal(signal.SIGALRM,expired)
    signal.alarm(45)
    try:
        rpc(1,'initialize',dict(clientInfo=dict(name='typeduo_lab',title='TypeDuo Lab',version='1.0'),capabilities={'experimentalApi':True}))
        rpc(None,'initialized',{})
        servers=rpc(2,'mcpServerStatus/list',{})
        print('servers',[(s['name'],list(s['tools'])) for s in servers if 'typeduo' in s['name']])
        assert any(s['name']=='typeduo_input' and set(s['tools'])==tools for s in servers)
        entries=rpc(3,'skills/list',dict(cwds=[str(work)],forceReload=True))
        found=[s for entry in entries for s in entry['skills'] if 'fill-and-verify-mac-text' in s['name']]
        print('skills',[(s['name'],s.get('enabled')) for s in found])
        assert len(found)==1 and found[0]['enabled']
        # Verify actual desktop backend dispatch separately from any model's tool choice.
        thread=rpc(4,'thread/start',dict(cwd=str(work),ephemeral=True,sandbox='read-only'))
        target=dict(threadId=thread['thread']['id'],server='typeduo_input')
        name='Plugin-'+secrets.token_hex(6)+'.rtf'
        args=dict(name=name,text='Forest Rain',bold='Forest',italic='Rain')
        output=rpc(5,'mcpServer/tool/call',dict(**target,tool='create_practice',arguments=args))
        receipt=json.loads(output['content'][0]['text'])
        assert receipt['state']==receipt['format']=='verified' and receipt['device']=='local'
        lookup=rpc(6,'mcpServer/tool/call',dict(**target,tool='input_receipt',arguments={'id':receipt['id']}))
        assert json.loads(lookup['content'][0]['text'])==receipt
        f=root/'Practice'/name
        assert subprocess.check_output(['/usr/bin/textutil','-convert','txt','-stdout',f])==b'Forest Rain'
        print('Codex app-server plugin write, readback and receipt passed',name)
    finally:
        signal.alarm(0)
        p.stdin.close()
        try:p.wait(4)
        except subprocess.TimeoutExpired:p.terminate();p.wait(4)
def claude(cli,work):
    cache('claude')
    data=subprocess.check_output([cli,'plugin','list','--json'],env=env,cwd=work,timeout=30)
    plugins=[x for x in json.loads(data) if x['id']=='typeduo-input@typeduo-lab']
    assert len(plugins)==1 and plugins[0]['enabled']
    mcp=plugins[0]['mcpServers']['typeduo_input']
    assert all(mcp[k]==v for k,v in expected.items())
    result=subprocess.check_output([cli,'mcp','list'],cwd=work,env=env,timeout=30).decode()
    assert any('plugin:typeduo-input:typeduo_input' in s and '✔ Connected' in s for s in result.splitlines())
    print('Claude Code plugin connected')
with tempfile.TemporaryDirectory(prefix='typeduo-accept-') as work:
    if (profiles/'codex/config.toml').exists():codex(shutil.which('codex'),work)
    if (profiles/'claude/settings.json').exists():claude(sys.argv[1],work)
