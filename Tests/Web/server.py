from pathlib import Path
import sqlite3,subprocess,json,sys,os,secrets,re,time
from http.server import BaseHTTPRequestHandler,HTTPServer
d=Path(os.environ['LAB_DIR']).resolve()
db=d/'site/drafts.sqlite'
def new(tag,engine,mode):
    key=secrets.token_hex(12)
    with sqlite3.connect(db) as con:
        con.execute('insert into drafts(tag,k,engine,mode) values(?,?,?,?)',(tag,key,engine,mode))
    return (d/'origin').read_text()+'/doc/'+key
def data(tag):
    with sqlite3.connect(db) as con:
        row=con.execute('select engine,mode,doc,writes,reads,changes from drafts where tag=?',(tag,)).fetchone()
        return dict(engine=row[0],mode=row[1],model=json.loads(row[2]),writes=row[3],reads=row[4],changes=row[5])
def run():
    src=Path(__file__).resolve().parent
    assets=Path(os.environ.get('LAB_ASSETS',src))
    node=assets/'web/node_modules' if (assets/'web').is_dir() else assets/'node_modules'
    dist=assets/'package/dist'
    subprocess.run([node/'.bin/esbuild',src/'editor.js','--bundle','--outfile='+str(d/'site/editor.js')],check=True,env=dict(os.environ,NODE_PATH=str(node.resolve())))
    js=(dist/'quill.js').read_bytes()+b'\n;'+(d/'site/editor.js').read_bytes()
    css=(dist/'quill.snow.css').read_text()
    page=('''<!doctype html><meta charset="utf-8"><title>手记</title><style>'''+css+'''
    body{margin:6vh auto;max-width:680px;font:18px system-ui}p{margin:0}#body{height:auto}
    [contenteditable]{min-height:180px;border:1px solid #ddd;padding:1em;font:18px system-ui;white-space:pre-wrap}
    </style><h1>手记</h1><output>已保存</output><div id="body"></div><div id="second"></div><input aria-label="栏目" value="保留"><script src="/editor.js"></script>''').encode()
    con=sqlite3.connect(db)
    con.execute("""create table if not exists drafts(tag text unique,k text primary key,engine text,mode text,
                 doc text default 'null',writes integer default 0,reads integer default 0,changes integer default 0)""")
    class Handler(BaseHTTPRequestHandler):
        def log_message(self,*args):pass
        def send(self,t,b):
            self.send_response(200)
            self.send_header('Content-Type',t+'; charset=utf-8')
            self.send_header('Cache-Control','no-store')
            self.send_header('Content-Security-Policy',"default-src 'none'; connect-src 'self'; style-src 'unsafe-inline'; script-src 'self'; form-action 'none'; frame-ancestors 'none'")
            self.send_header('Content-Length',str(len(b)));self.end_headers();self.wfile.write(b)
        def handle_doc(self,write):
            if 'http://'+self.headers.get('Host','')!=origin:return self.send_error(403)
            if not write and self.path=='/editor.js':return self.send('application/javascript',js)
            m=re.fullmatch('/doc/([a-f0-9]{24})(/data)?',self.path)
            if not m:return self.send_error(404)
            key=m[1]
            row=con.execute('select engine,mode,doc from drafts where k=?',(key,)).fetchone()
            if not row:return self.send_error(404)
            engine,mode,doc=row
            if write:
                size=int(self.headers.get('Content-Length','0'))
                if m[2] or self.headers.get('Origin')!=origin or not 0<size<65536:return self.send_error(403)
                model=json.loads(self.rfile.read(size))
                if mode=='drop':model=None
                if mode=='strip':
                    def strip(v):
                        if isinstance(v,dict):return {k:strip(o) for k,o in v.items() if k not in ('marks','attributes')}
                        return list(map(strip,v)) if isinstance(v,list) else v
                    model=strip(model)
                if mode=='stale':model=[{'insert':'旧稿\n'}]
                con.execute('update drafts set doc=?,writes=writes+1,changes=? where k=?',
                            (json.dumps(model),int(self.headers.get('X-Changes','0')),key));con.commit()
                return self.send('application/json',b'{}')
            if not m[2]:return self.send('text/html',page)
            con.execute('update drafts set reads=reads+1 where k=?',(key,));con.commit()
            self.send('application/json',json.dumps(dict(engine=engine,mode=mode,model=json.loads(doc))).encode())
        def do_GET(self):self.handle_doc(False)
        def do_POST(self):self.handle_doc(True)
    with HTTPServer(('127.0.0.1',0),Handler) as server:
        origin='http://127.0.0.1:'+str(server.server_port)
        (d/'origin').write_text(origin)
        server.timeout=.3
        while not (d/'stop').exists():server.handle_request()
if __name__=='__main__':run()
