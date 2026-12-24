# 下載停住又不取消：逾時（5 秒）後要自己結束。用法 python download_stall_test.py <repo> [port]
import sys,os,re,shutil,subprocess,threading,tempfile
from http.server import *
PORT=int((sys.argv+['9201'])[2]) if len(sys.argv)>2 else 9201
T=tempfile.mkdtemp(prefix='hubtest-stall-'); go=threading.Event()
class G(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'   # HTTP/1.0 在 Windows 上會被重設連線
    def log_message(s,*a): pass
    def do_GET(s):
        s.send_response(200); s.send_header('Content-Length','300000'); s.end_headers()
        try:
            s.wfile.write(b'x'*100000); s.wfile.flush()
            if s.path=='/ok': s.wfile.write(b'x'*200000)
            else: go.wait(25); s.close_connection=True
        except OSError: pass
v=ThreadingHTTPServer(('127.0.0.1',PORT),G); v.daemon_threads=True; v.handle_error=lambda *a:None; threading.Thread(target=v.serve_forever,daemon=True).start()
t=open(sys.argv[1]+r'\hub\Tool-Updates.ps1',encoding='utf-8-sig',newline='').read(); assert t.count("Scheme -ne 'https'")>=1
open(T+r'\u.ps1','w',encoding='utf-8-sig',newline='').write(t.replace("Scheme -ne 'https'","Scheme -ne 'http'"))
open(T+r'\t.ps1','w',encoding='utf-8-sig').write(r'''
[Console]::OutputEncoding=[Text.Encoding]::UTF8; . "$PSScriptRoot\u.ps1"
$n=0; foreach($u in @('ok')*20+'stall'){ $n++; $p="$PSScriptRoot\$u$n.bin"; $l=[hashtable]::Synchronized(@{received=0L}); $w=[Diagnostics.Stopwatch]::StartNew(); $m='完成'
  try { Get-ToolReleaseFile ([pscustomobject]@{url="http://127.0.0.1:@P@/$u";size=300000}) $p 5000 $l } catch { $m="$_" }
  $del=try{[IO.File]::Delete($p);$true}catch{$false}
  "$u 秒=$([math]::Round($w.Elapsed.TotalSeconds,1)) received=$($l.received) 檔案可刪=$del 結果=$m" }
'''.replace('@P@',str(PORT)))
r=subprocess.run(['powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-File',T+r'\t.ps1'],capture_output=True,timeout=60); print(r.stdout.decode('utf-8','replace')+r.stderr.decode('utf-8','replace')); go.set(); shutil.rmtree(T,ignore_errors=True)
