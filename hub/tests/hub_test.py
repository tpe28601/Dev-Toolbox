# Hub 測試（Windows）：全部在 %TEMP%\hubtest 進行，不碰使用者的 Hub。用法 python hub_test.py [repo]
import os,sys,json,re,shutil,subprocess,time,threading,zipfile,hashlib,urllib.request,urllib.error,textwrap,glob
import socket
from concurrent.futures import ThreadPoolExecutor
from http.server import *
REPO=(sys.argv[1] if len(sys.argv)>1 else os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))); T=os.path.join(os.environ['TEMP'],'hubtest'); S=T+r'\inst'; D=T+r'\data'; P=T+r'\pkg'
H='http://127.0.0.1:8900'; G='git-ref-manager'
if os.path.exists(T): sys.exit(T+' already exists')
os.makedirs(D)
FAKE='''
import sys,os,json,time
from http.server import *
D=os.path.dirname(os.path.abspath(__file__)); C=json.load(open(D+'/cfg.json')); M=json.load(open(D+'/tool.json')); time.sleep(C.get('start',0))
def lg(x):
    n=time.time()
    try: open(r'@R@','a',encoding='utf-8').write(time.strftime('%H:%M:%S',time.localtime(n))+'.%03d'%(n%1*1000)+f" {os.getpid()} {M['id']} {M['version']} {x}\\n")
    except Exception: pass
class H(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'   # 跟真正的工具一樣；HTTP/1.0 在 Windows 上偶爾會被重設連線
    def log_message(s,*a): pass
    def r(s,o):
        b=json.dumps(o).encode(); s.send_response(200); s.send_header('Content-Type','application/json'); s.send_header('Content-Length',str(len(b))); s.command=='POST' and s.send_header('Connection','close'); s.end_headers(); s.wfile.write(b)
    def do_GET(s):
        p=s.path.split('?')[0]; lg('GET '+s.path)
        if p=='/api/health': s.r({'ok':not C.get('bad'),'id':M['id'],'version':M['version'],'pid':os.getpid()})
        elif p=='/boom':
            sys.stderr.buffer.write('錯誤：測試用的意外結束\\n'.encode('cp950')); sys.stderr.flush(); os._exit(3)
        else:
            try: s.r(json.load(open(r'@J@'))[M['id']][p])
            except Exception: s.send_error(404) if M['id']=='git-ref-manager' and p=='/api/jobs' else s.r({'ok':True})
    def do_POST(s):
        s.rfile.read(int(s.headers.get('Content-Length') or 0)); lg('POST '+s.path); s.r({'ok':True})
        if not C.get('ignore'): lg('EXIT'); os._exit(0)
p=int(M['web']['defaultPort']); s=ThreadingHTTPServer(('127.0.0.1',p),H); lg(f'START {p}'); print(f'READY http://127.0.0.1:{p}',flush=True); s.serve_forever()
'''.replace('@J@',T+r'\jobs.json').replace('@R@',T+r'\tool-req.log')
def mk(d,i,v,port,cfg):
    os.makedirs(d); open(d+r'\web.py','w',encoding='utf-8').write(FAKE); json.dump(cfg,open(d+r'\cfg.json','w'))
    json.dump({'specVersion':1,'kind':'tool','id':i,'name':i,'version':v,'runtime':{'kind':'python','min':'3.11'},'web':{'entry':'web.py','defaultPort':port,'health':'/api/health'}},open(d+r'\tool.json','w'))
def setj(o): json.dump(o,open(T+r'\j.tmp','w')); os.replace(T+r'\j.tmp',T+r'\jobs.json')
def rd(p): return open(p,encoding='utf-8-sig',newline='').read()
def wr(p,t): open(p,'w',encoding='utf-8-sig',newline='').write(t)
os.makedirs(S)
for x in ('hub','ui-kit'): shutil.copytree(REPO+'\\'+x,S+'\\'+x)
for x in ('tool.json','Run-Hub.bat'): shutil.copy(REPO+'\\'+x,S)
for f in glob.glob(S+r'\hub\*.ps1'):
    t=rd(f); wr(f,t.replace('https://github.com/','http://127.0.0.1:8990/').replace('https://api.github.com/','http://127.0.0.1:8990/api/').replace("Scheme -ne 'https'","Scheme -ne 'http'").replace("'^Dev-Toolbox$'","'^Dev-Toolbox-hubtest$'").replace("'^(Dev-Toolbox|","'^(Dev-Toolbox-hubtest|"))
f=S+r'\hub\Tool-Install.ps1'; t=rd(f); HL=T+r'\http.log'
W="try { [IO.File]::AppendAllText('%s', \"$((Get-Date).ToString('HH:mm:ss.fff')) %%s`r`n\") } catch { }"%HL
i=t.index('function Invoke-ToolHttp'); o='    } catch { return $null }'; k=t.index(o,i); assert k<t.index('\nfunction ',i+5)
t=t[:k]+"    } catch { $e = $_.Exception; $web = $e; while ($web -and $web -isnot [Net.WebException]) { $web = $web.InnerException }; "+W%"HTTP-ERR $Method $Url status=$($web.Status) $($e.ToString() -replace '\\s*\\r?\\n\\s*', ' / ')"+"; return $null }"+t[k+len(o):]
o="            if (-not $health.ok -or $health.id -cne $id) {"; assert t.count(o)==1
t=t.replace(o,o+"\r\n                $dp = try { [Diagnostics.Process]::GetProcessById([int]$started.pid) } catch { }; $dx = if ($dp) { try { if ($dp.HasExited) { \"exit=$($dp.ExitCode)\" } else { 'alive' } } catch { \"$_\" } } else { 'gone' }; "+W%"HEALTH-BAD $id $($Offer.version) pid=$($started.pid) url=$($started.url) proc=$dx health=[$($health | ConvertTo-Json -Compress)]")
wr(f,t)
f=S+r'\hub\Hub-Web.ps1'; t=rd(f); LL=T+r'\loop.log'
o='            if ($hctx) { Handle-Client $hctx }'; assert t.count(o)==1
tm=lambda code,name: "$lw = [Diagnostics.Stopwatch]::StartNew(); %s; if ($lw.ElapsedMilliseconds -gt 300) { try { [IO.File]::AppendAllText('%s', \"$((Get-Date).ToString('HH:mm:ss.fff')) $PID $($lw.ElapsedMilliseconds)ms %s`r`n\") } catch { } }"%(code,LL,name)
t=t.replace(o,'            if ($hctx) { '+tm('Handle-Client $hctx','REQ $($hctx.Request.HttpMethod) $($hctx.Request.RawUrl)')+' }')
m='        Step-PendingResponses\r\n        Step-SendingResponses\r\n        Step-UpdateJob\r\n        Step-UpdateQueue\r\n        Step-PortTakeOver\r\n        Step-ToolWatch\r\n'; assert t.count(m)==1
t=t.replace(m,''.join('        '+tm(x,x)+'\r\n' for x in ('Step-PendingResponses','Step-SendingResponses','Step-UpdateJob','Step-UpdateQueue','Step-PortTakeOver','Step-ToolWatch')))
wr(f,t)
shutil.copytree(S,P+r'\hub'); j=json.loads(rd(P+r'\hub\tool.json')); j['version']='9.9.9'; json.dump(j,open(P+r'\hub\tool.json','w'))
# 測試用的圖示：固定 port 8900、訊息框改寫到檔案並自動回答、檔案 cmd-close 代替按「關閉 Hub」
f=S+r'\hub\Hub-Tray.ps1'; t=rd(f); LOG=T+r'\tray.log'
def sub(a,b):
    global t
    assert t.count(a)==1,a; t=t.replace(a,b)
sub("    if (-not $script:HasDataDir) { $arguments","    $arguments += '-Port', '8900', '-Force'\r\n    if (-not $script:HasDataDir) { $arguments")
sub("    # 沒有主視窗，用置頂","    [IO.File]::AppendAllText('%s', \"MSG[$Buttons] $($Text -replace '\\s*\\n\\s*',' | ')`n\"); return $(if ($Buttons -eq 'YesNo') { 'Yes' } else { 'OK' })\r\n    # 沒有主視窗，用置頂"%LOG)
sub("    $script:Tray.ShowBalloonTip(10000, $title,","    [IO.File]::AppendAllText('%s', \"BALLOON[$icon][$($script:BalloonTool)] $title :: $($text -replace '\\n',' | ')`n\")\r\n    $script:Tray.ShowBalloonTip(10000, $title,"%LOG)
sub("add_Tick({ Step-Tray })","add_Tick({ if ([IO.File]::Exists('%s')) { [IO.File]::Delete('%s'); Close-Hub }; Step-Tray })"%((T+r'\cmd-close',)*2))
wr(f,t)
mk(S+r'\tools\Git-Ref-Manager',G,'0.0.1',8954,{'start':2}); mk(S+r'\updates\git-ref-manager\0.0.2',G,'0.0.2',8954,{'start':2}); mk(S+r'\updates\git-ref-manager\0.0.3',G,'0.0.3',8954,{'bad':1})
open(S+r'\updates\git-ref-manager\active.txt','w').write('0.0.2')
mk(S+r'\tools\Build-Runner','build-runner','0.1.0',8956,{}); mk(S+r'\tools\Code-Flow','code-flow','0.1.0',8957,{'ignore':1}); mk(P+r'\br','build-runner','0.2.0',8956,{}); mk(T+r'\imp\my-tool','my-tool','0.1.0',8958,{}); mk(P+r'\cf','code-flow','0.2.0',8957,{'ignore':1}); mk(P+r'\grm',G,'0.0.9',8954,{'start':1})
def z(src,name):
    with zipfile.ZipFile(P+'\\'+name,'w') as q:
        for r,_,fs in os.walk(src):
            for x in fs: q.write(os.path.join(r,x),os.path.relpath(os.path.join(r,x),src))
z(P+r'\grm','git-ref-manager-0.0.9.zip'); z(P+r'\hub','dev-toolbox-9.9.9.zip'); z(P+r'\br','build-runner-0.2.0.zip'); z(P+r'\cf','code-flow-0.2.0.zip')
R={G:(G,'0.0.9'),'build-runner':('build-runner','0.2.0'),'code-flow':('code-flow','0.2.0'),'Dev-Toolbox':('dev-toolbox','9.9.9')}
man=lambda i,v: json.dumps({'version':v,'file':f'{i}-{v}.zip','minHub':'0.1.0'}).encode()
class GH(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(s,*a): pass
    def do_GET(s):
        n=s.path.split('/')[-1]
        if '/api/repos' in s.path:
            r=s.path.split('/')[4]; o=[]
            if r in R:
                i,v=R[r]; q=open(P+f'\\{i}-{v}.zip','rb').read(); m=man(i,v); h=lambda b:'sha256:'+hashlib.sha256(b).hexdigest()
                o=[{'tag_name':'v'+v,'draft':False,'prerelease':False,'body':'x','html_url':'','published_at':'2026-12-01T00:00:00Z','assets':[{'name':f'{i}-{v}.zip','state':'uploaded','size':len(q),'digest':h(q)},{'name':f'{i}-{v}.update.json','state':'uploaded','size':len(m),'digest':h(m)}]}]
            b=json.dumps(o).encode()
        elif n.endswith('.json'): i,v=[x for x in R.values() if n.startswith(x[0])][0]; b=man(i,v)
        else: time.sleep(2); b=open(P+'\\'+n,'rb').read()
        s.send_response(200); s.send_header('Content-Type','application/json'); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b)
threading.Thread(target=ThreadingHTTPServer(('127.0.0.1',8990),GH).serve_forever,daemon=True).start()
def req(p,b=None):
    r=urllib.request.Request(H+p,None if b is None else json.dumps(b).encode(),{} if b is None else {'Content-Type':'application/json','X-Toolbox-Request':'1','Origin':H})
    try: return json.load(urllib.request.urlopen(r,timeout=60))
    except urllib.error.HTTPError as e: return json.loads(e.read().decode())
tool=lambda i:[x for x in req('/api/tools')['tools'] if x['id']==i][0]
bad=[]
def ck(n,ok,info=''):
    print(('PASS ' if ok else 'FAIL ')+n,str(info)[:600],flush=True); ok or bad.append(n)
def until(f,s=25):
    e=time.time()+s
    while time.time()<e:
        try:
            v=f()
            if v: return v
        except Exception: pass
        time.sleep(.2)
log=lambda:open(LOG,encoding='utf-8').read() if os.path.exists(LOG) else ''
def job():
    while True:
        j=req('/api/tools/update/progress')['job']
        if j['state']!='running': return j
        time.sleep(.1)
def pick(v): req('/api/tools/update/pick',{'id':G,'version':v}); r=req('/api/tools/update/apply',{'id':G,'version':v,'pick':True,'restart':True}); return job() if r.get('ok') else r
hms=lambda:time.strftime('%H:%M:%S')
def diag(t0):
    for n in ('http.log','tool-req.log'):
        x=[l for l in (open(T+'\\'+n,encoding='utf-8',errors='replace').read().splitlines() if os.path.exists(T+'\\'+n) else []) if l[:8]>=t0 and ('build-runner' in l or '8956' in l)]
        print(f'--- {n} 自 {t0} 起 {len(x)} 行'); print('\n'.join(l[:900] for l in x[-60:]),flush=True)
def slow(fn):
    m=[0]; go=[1]
    def w():
        while go[0]: a=time.time(); req('/api/health'); m[0]=max(m[0],time.time()-a); time.sleep(.03)
    h=threading.Thread(target=w); h.start(); r=fn(); go[0]=0; h.join(); return r,round(m[0]*1000)
env=dict(os.environ,LOCALAPPDATA=T+r'\lad',DEVTOOLBOX_PYTHON=sys.executable); os.makedirs(T+r'\lad'); env['DEVTOOLBOX_DATA']=T+r'\dt'
os.makedirs(T+r'\dt\build-runner')
with open(T+r'\dt\build-runner\history.jsonl','w',encoding='utf-8') as q:
    now=time.time(); mid=time.mktime(time.localtime(now)[:3]+(0,0,0,0,0,-1)); step=(now-mid)/60
    for k in range(60): q.write(json.dumps({'id':'%032x'%k,'workspace':'WS','recipe':'R','state':'failed' if k%10==0 else 'stopped' if k%12==1 else 'success','startedAt':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime(mid+k*step)),'endedAt':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime(mid+k*step+1))})+'\n')
tray=subprocess.Popen(['powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-STA','-WindowStyle','Hidden','-File',S+r'\hub\Hub-Tray.ps1','-InstallationRoot',S,'-DataDir',D,'-NoWindow'],env=env,creationflags=0x08000000)
print('tray pid',tray.pid)
for n in ('install-rollback','update-queue','git-ref-jobs','activity-and-switch'):
    x=subprocess.run(['powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-Command',"[Console]::OutputEncoding=[Text.Encoding]::UTF8; Set-Location '%s'; & '%s'"%(REPO,os.path.join(os.path.dirname(os.path.abspath(__file__)),n+'.ps1'))],capture_output=True,env=dict(os.environ,HOME=T)); o=(x.stdout+x.stderr).decode('utf-8','replace')
    ck('單元 '+n,all(k in o for k in {'install-rollback':['還原 True 重啟時已還原 True','占用 True True True','指標暫存壞掉 True','指標短暫占用 True','指標一直占用 True','切換版本 True'],'update-queue':['timeout: fresh=True status=stale block=[查','failed: status=stale'],'git-ref-jobs':['first=7 '],'activity-and-switch':['single: status commit status busy active=2.0.0','outside: status commit status active=2.0.0 pinned=2.0.0','restarted: status commit status active=2.0.0 pinned=2.0.0','"stopped":1']}[n]),o)
try:
    ck('啟動',until(lambda:req('/api/health')['ok'],40))
    iso=time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime(time.time()-90))
    br=lambda s:{'build-runner':{'/api/jobs':{'ok':True,'result':[{'id':'a'*32,'state':s,'workspace':'WS1','recipe':'Release','startedAt':iso,'step':'build','message':'x.c(3): error' if s=='failed' else None}]}}}
    setj(br('running'))
    for i in ('build-runner','code-flow',G): r=req('/api/tools/start',{'id':i}); ck('啟動 '+i,r.get('ok'),'' if r.get('ok') else r)
    r,ms=slow(lambda:pick('0.0.1')); ck('切換版本',r.get('state')=='done' and tool(G)['version']=='0.0.1',(r,f'最長等 {ms}ms')); ck('切換時不擋其他請求',ms<500,ms)
    r=pick('0.0.3'); ck('壞版本退回',r.get('state')=='failed' and tool(G)['version']=='0.0.1' and tool(G)['running'],r.get('error'))
    ck('切換不算意外結束',not tool(G)['crash'] and 'crash' not in rd(D+r'\hub-events.json') if os.path.exists(D+r'\hub-events.json') else not tool(G)['crash'])
    ck('進行中的工作',until(lambda:tool('build-runner')['jobs'],8),tool('build-runner')['jobs'])
    setj(br('failed')); ck('失敗通知',until(lambda:'BALLOON[Warning][build-runner]' in log(),12),log())
    a=req('/api/activity'); ck('今天的工作（DEVTOOLBOX_DATA）',a.get('today',{}).get('total')==60 and a['today']['fail']==6,a.get('today'))
    ck('取消的工作另外計算',a['today'].get('stopped')==5,a['today']); n=log().count('BALLOON[Warning]'); o=br('failed'); o['build-runner']['/api/jobs']['result'].insert(0,dict(o['build-runner']['/api/jobs']['result'][0],id='b'*32,recipe='Quick')); setj(o)
    ck('很快失敗也通知',until(lambda:'Quick' in log() and log().count('BALLOON[Warning]')==n+1,12),log().splitlines()[-1:])
    setj(br('running')); until(lambda:tool('build-runner')['jobs'],8)
    import ctypes; bp=ctypes.windll.kernel32.OpenProcess(0x0800,False,tool('build-runner')['running']['pid']); ctypes.windll.ntdll.NtSuspendProcess(ctypes.c_void_p(bp))
    ck('狀態過期',until(lambda:tool('build-runner')['jobsInfo']['status']=='stale',30),tool('build-runner')['jobsInfo']); r,ms=slow(lambda:req('/api/tools/jobs/refresh',{})); ck('重查時不擋其他請求',ms<500,(ms,str(r)[:80]))
    ctypes.windll.ntdll.NtResumeProcess(ctypes.c_void_p(bp)); ck('恢復後正常',until(lambda:tool('build-runner')['jobsInfo']['status']=='ok',15))
    for i in ('build-runner','code-flow'): req('/api/tools/update/check',{'id':i,'force':True})
    cp=tool('code-flow')['running']['pid']; r,ms=slow(lambda:(req('/api/tools/update/all',{'items':[{'id':'build-runner','version':'0.2.0'},{'id':'code-flow','version':'0.2.0'}]}),until(lambda:not req('/api/tools/update/progress')['queue']['running'],50)))
    q=req('/api/tools/update/progress')['queue']['rows']; ck('全部更新：有工作的跳過',q[0]['state']=='skip' and tool('build-runner')['version']=='0.1.0',q); t=tool('code-flow')
    ck('Code Flow 自動停止並更新',q[1]['state']=='done' and t['version']=='0.2.0' and t['running'] and t['running']['pid']!=cp and not t['crash'],(t['version'],t['running'])); ck('全部更新時不擋其他請求',ms<500,ms)
    two=br('running'); two['build-runner']['/api/jobs']['result'].insert(0,dict(two['build-runner']['/api/jobs']['result'][0],id='c'*32,recipe='New'))
    def one(ids,mid=None):
        req('/api/tools/update/check',{'id':'build-runner','force':True}); r=req('/api/tools/update/apply',{'id':'build-runner','version':'0.2.0','restart':True,'jobs':ids})
        if mid: time.sleep(.4); mid()
        return job() if r.get('ok') else r
    bp=tool('build-runner')['running']['pid']; hit={}
    def mid(): hit['clear']=req('/api/tools/library',{'action':'clearData','id':'build-runner','confirm':True,'path':T+r'\dt\build-runner'}); hit['reset']=req('/api/settings/reset',{'confirm':True}); setj(two)
    r=one(['a'*32],mid); t=tool('build-runner'); ck('下載期間的新工作不中斷',r['state']=='failed' and '新的工作' in r['error'] and t['version']=='0.1.0' and t['running']['pid']==bp,r.get('error'))
    ck('下載期間不能清資料、重設',all(x.get('error',{}).get('code')=='UPDATE_BUSY' for x in hit.values()) and os.path.exists(T+r'\dt\build-runner\history.jsonl'),hit)
    t0=hms(); r=one(['a'*32,'c'*32]); t=tool('build-runner'); r['state']=='done' or diag(t0); ck('確認過的工作可以中斷並更新',r['state']=='done' and t['version']=='0.2.0' and t['running'],r.get('error'))
    def swap():
        v='0.1.0' if tool('build-runner')['version']=='0.2.0' else '0.2.0'; q=req('/api/tools/update/pick',{'id':'build-runner','version':v}); r=req('/api/tools/update/apply',{'id':'build-runner','version':v,'pick':True,'restart':True,'jobs':['a'*32,'c'*32]}); r=job() if r.get('ok') else r
        t=tool('build-runner'); return r.get('state')=='done' and t['version']==v and bool(t['running']),v,r.get('error'),q if not q.get('ok') else ''
    miss=[]
    for k in range(10):
        t0=hms(); s=swap()
        if not s[0]: miss.append((k+1,)+s[1:]); len(miss)==1 and diag(t0)
    ck('來回切換 10 次',not miss,f'失敗 {len(miss)} 次 {miss}')
    for k in range(3):
        if tool('build-runner')['version']!='0.2.0': swap()
    ck('切換後停在 0.2.0',tool('build-runner')['version']=='0.2.0' and tool('build-runner')['running'])
    try: urllib.request.urlopen('http://127.0.0.1:8956/boom',timeout=5)
    except Exception: pass
    ck('意外結束通知',until(lambda:'意外結束' in log(),10),log().splitlines()[-1:]); ck('結束代碼',(tool('build-runner')['crash'] or {}).get('code')==3,tool('build-runner')['crash'])
    l=req('/api/tools/log?id=build-runner'); ck('記錄（cp950 錯誤訊息）','測試用的意外結束' in l['errors'],l)
    req('/api/tools/stop',{'id':'code-flow'}); time.sleep(1.5); ck('正常停止不通知',not tool('code-flow')['crash'])
    req('/api/tools/stop',{'id':G}); th=threading.Thread(target=lambda:req('/api/tools/start',{'id':G})); req('/api/tools/update/pick',{'id':G,'version':'0.0.2'}); th.start(); time.sleep(.7)
    r=req('/api/tools/update/apply',{'id':G,'version':'0.0.2','pick':True,'restart':True}); th.join(); ck('啟動中不能切換版本',r.get('error',{}).get('code')=='ALREADY_STARTING' and tool(G)['version']=='0.0.1' and tool(G)['running'],r)
    req('/api/tools/stop',{'id':G}); req('/api/tools/update/check',{'id':G,'force':True}); r=req('/api/tools/update/apply',{'id':G,'version':'0.0.9','restart':False}); time.sleep(.3); s=req('/api/tools/start',{'id':G}); r=job() if r.get('ok') else r
    ck('下載期間啟動的工具不會被換掉',s.get('ok') and r.get('state')=='failed' and tool(G)['version']=='0.0.1' and tool(G)['running'],r.get('error'))
    # 重設設定：啟動中、匯入的工具執行中都要擋；只有內附工具執行中可以重設
    has=lambda i:[x for x in req('/api/tools')['tools'] if x['id']==i]; rst=lambda:req('/api/settings/reset',{'confirm':True})
    req('/api/tools/stop',{'id':G}); until(lambda:not tool(G)['running'],10); out={}; th=threading.Thread(target=lambda:out.update(req('/api/tools/start',{'id':G}))); th.start(); time.sleep(.7); r=rst(); th.join()
    ck('啟動中不能重設',not r.get('ok') and r.get('error',{}).get('code')=='ALREADY_STARTING',r); ck('啟動中重設後工具仍在執行',out.get('ok') and tool(G)['running'],(out,tool(G)['running']))
    r=req('/api/tools/library',{'action':'import','path':T+r'\imp\my-tool'}); s=req('/api/tools/start',{'id':'my-tool'}); ck('匯入並啟動工具',r.get('ok') and s.get('ok') and tool('my-tool')['running'],(r,s))
    mp=tool('my-tool')['running']['pid']; r=rst(); ck('匯入的工具執行中不能重設',not r.get('ok') and r.get('error',{}).get('code')=='TOOL_RUNNING',r); ck('匯入登記還在、工具仍在執行',has('my-tool') and (tool('my-tool')['running'] or {}).get('pid')==mp,has('my-tool'))
    s=req('/api/tools/stop',{'id':'my-tool'}); until(lambda:not tool('my-tool')['running'],10); req('/api/tools/stop',{'id':G}); until(lambda:not tool(G)['running'],10); r=rst(); ck('匯入的工具停止後可以重設',r.get('ok') and not has('my-tool'),(s,r))
    s=req('/api/tools/start',{'id':G}); gp=tool(G)['running']['pid']; on=[x['id'] for x in req('/api/tools')['tools'] if x.get('running')]; r=rst(); ck('只有內附工具執行中可以重設',s.get('ok') and on==[G] and r.get('ok') and (tool(G)['running'] or {}).get('pid')==gp,(on,r))
    req('/api/settings',{'keepTools':True,'look':{'theme':'dark','accent':'blue','style':'term','bg':'graphite','side':'expanded'}})
    old=json.loads(rd(D+r'\hub.json')); r=req('/api/tools/update/check',{'id':G,'force':True}); r=req('/api/tools/update/apply',{'id':G,'version':'0.0.9','restart':True}); ck('下載更新',r.get('ok') and job()['state']=='done' and tool(G)['version']=='0.0.9',r)
    want=open(S+r'\hub\ui\app.js','rb').read()
    def fetch(n,wait):
        k=socket.socket(); k.setsockopt(socket.SOL_SOCKET,socket.SO_RCVBUF,4096); k.settimeout(60); k.connect(('127.0.0.1',8900)); k.sendall(b'GET /app.js HTTP/1.1\r\nHost: 127.0.0.1:8900\r\nConnection: close\r\n\r\n'); d=b''
        while True:
            c=k.recv(n)
            if not c: break
            d+=c; time.sleep(wait)
        k.close(); h,_,x=d.partition(b'\r\n\r\n'); return h.startswith(b'HTTP/1.1 200') and x==want
    a=time.time(); r,ms=slow(lambda:fetch(4096,.1)); ck('慢速讀取內容完整、不擋其他請求',r and ms<500,(r,f'最長等 {ms}ms',f'讀了 {time.time()-a:.1f} 秒'))
    with ThreadPoolExecutor(30) as ex: x=list(ex.map(lambda _:fetch(65536,0),range(30)))
    ck('同時 30 個連線都完整',len(x)==30 and all(x),f'{sum(x)}/30')
    r=req('/api/tools/update/check',{'id':'dev-toolbox','force':True}); print('hub check',str(r)[:300])
    r=req('/api/tools/update/apply',{'id':'dev-toolbox','version':'9.9.9','restart':True}); print('hub apply',str(r)[:200])
    a=time.time(); n=until(lambda:(lambda x:x if x['pid']!=old['pid'] and x['url']==H and req('/api/health')['version']=='9.9.9' else None)(json.loads(rd(D+r'\hub.json'))),45)
    ck('Hub 更新後保留網址',n,(old,n,round(time.time()-a,1))); ck('外觀保留',req('/api/settings')['settings'].get('look',{}).get('style')=='term')
    ck('圖示還在',tray.poll() is None); ck('工具繼續執行',tool(G)['running'],tool(G)['running']); ck('更新後工具可嵌入',req('/api/tools/embed-check',{'id':G}))
    # 忙碌中的 Hub：先暫停行程 6 秒，再請它關閉；不應顯示沒回應
    k=log(); pid=json.loads(rd(D+r'\hub.json'))['pid']
    import ctypes; hp=ctypes.windll.kernel32.OpenProcess(0x0800,False,pid); ctypes.windll.ntdll.NtSuspendProcess(ctypes.c_void_p(hp))
    open(T+r'\cmd-close','w').close(); print('suspended',hms()); time.sleep(9); alive=tray.poll() is None; ctypes.windll.ntdll.NtResumeProcess(ctypes.c_void_p(hp)); print('resumed',hms(),flush=True)
    ck('忙碌時等待關閉',alive and until(lambda:tray.poll() is not None,20) and not os.path.exists(D+r'\hub.json'),log()[len(k):]); ck('沒有誤報','沒有回應' not in log()[len(k):]); ck('圖示結束代碼',tray.poll()==0,tray.poll())
finally:
    ps=[]
    if tray.poll() is None: ps.append(tray.pid)
    q=subprocess.run(['powershell.exe','-NoProfile','-Command',"Get-CimInstance Win32_Process | ? { $_.CommandLine -like '*\\hubtest\\*' -and $_.ProcessId -ne $PID -and $_.CommandLine -notlike '*hub_test.py*' } | % { $_.ProcessId }"],capture_output=True,text=True).stdout.split()
    for x in {*map(str,ps),*q}: subprocess.run(['taskkill','/F','/PID',x],capture_output=True)
    time.sleep(2); eg=subprocess.run(['powershell.exe','-NoProfile','-Command',"$a=Get-CimInstance Win32_Process -Filter \"Name='msedge.exe'\"; $a | ? { $_.CommandLine -like '*crashpad-handler*' -and $_.CommandLine -like '*\\Temp\\hubtest\\lad\\*' } | % { $k=$_.ParentProcessId; $a | ? ProcessId -eq $k | % { $_.ProcessId } }"],capture_output=True,text=True).stdout.split()
    for x in eg: subprocess.run(['taskkill','/T','/F','/PID',x],capture_output=True)
    print('cleaned test Edge',eg)
    print('cleaned test processes',q); print('events',rd(D+r'\hub-events.json') if os.path.exists(D+r'\hub-events.json') else ''); print('traylog',log())
    for f in glob.glob(D+r'\jobs\hub-*.err'): x=open(f,errors='replace').read().strip(); x and print(f,x[-800:])
print('FAILED:',bad); sys.exit(bool(bad))
