import json,subprocess,tempfile,sys,os,select
from pathlib import Path
assert __debug__
os.umask(0o077)
src=Path(__file__).resolve().parent.parent
with tempfile.TemporaryDirectory(prefix="typeduo-link-") as temp:
    d=Path(temp);a=d/'client';b=d/'listener';bin=d/'probe'
    a.mkdir();b.mkdir()
    subprocess.run(['swiftc','-swift-version','5','-parse-as-library',src/'Sources/Wire.swift',src/'Sources/RelayIdentity.swift',src/'Tests/LinkFixture.swift','-o',bin],check=True)
    def identity(folder):
        return subprocess.check_output([bin,folder,'identity'],text=True,timeout=7).strip()
    x,y=identity(a),identity(b)
    assert x!=y and x==identity(a) and y==identity(b)
    for folder,fp in [(a,y),(b,x)]:
        (folder/'peer.json').write_text(json.dumps(dict(ip='10.0.0.50',title='Fixture',fingerprint=fp)))
    p=subprocess.Popen([bin,b,'listen'],stdout=subprocess.PIPE,text=True)
    try:
        assert select.select([p.stdout],[],[],10)[0]
        port=p.stdout.readline().strip()
        assert port.isnumeric()
        subprocess.run([bin,a,'connect',port],check=True,timeout=20)
        out=p.communicate(timeout=4)[0]
        assert p.returncode==0 and 'revoked' in out
        assert not (b/'peer.json').exists()
        print("separate identities, TLS frames and revocation OK")
    finally:
        if p.poll() is None:p.terminate();p.wait()
