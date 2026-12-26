# 背景安裝、取消、一次安裝多個、工作記錄的 Windows 測試。全部在 %TEMP%\hubtest-<名稱> 進行，不碰使用者的 Hub。
# 用法：python update_test.py activity <repo> [<舊版 repo>]；python update_test.py download|extract|batch|hubself|ui <repo>
# 設 HUBTEST_TAG=x 可以同時測另一份程式。
# 每一種的 port 和資料夾都不同，可以同時跑，也可以和 hub_test.py 同時跑。
import os,sys,json,re,shutil,subprocess,time,threading,zipfile,hashlib,urllib.request,urllib.error,glob,ctypes,random
from http.server import *
HERE=os.path.dirname(os.path.abspath(__file__)); MODE=sys.argv[1]
BASE={'activity':9010,'download':9040,'extract':9070,'batch':9100,'hubself':9130,'ui':9160}[MODE]; TAG=os.environ.get('HUBTEST_TAG',''); BASE+=300 if TAG else 0; T=os.path.join(os.environ['TEMP'],'hubtest-'+MODE+TAG)
if os.path.exists(T): sys.exit(T+' already exists')
os.makedirs(T); PORT=BASE; GHP=BASE+1; H=f'http://127.0.0.1:{PORT}'
bad=[]
def ck(n,ok,info=''):
    print(time.strftime('%H:%M:%S ')+('PASS ' if ok else 'FAIL ')+n,str(info)[:700],flush=True); ok or bad.append(n)
def req(p,b=None,h=None,timeout=60):
    h=h or H; r=urllib.request.Request(h+p,None if b is None else json.dumps(b).encode(),{} if b is None else {'Content-Type':'application/json','X-Toolbox-Request':'1','Origin':h})
    try:
        for k in range(3):
            try: return json.load(urllib.request.urlopen(r,timeout=timeout))
            except ConnectionResetError:   # 只重試直接問假工具的 GET；Hub 的回應被重設要算失敗
                if b is not None or h==H or k==2: raise
                print('   假工具重設連線，重試',p,flush=True)
    except urllib.error.HTTPError as e:
        s=e.read().decode('utf-8','replace')
        try: return dict(json.loads(s),_status=e.code)
        except Exception: return {'_status':e.code,'_body':s}
def until(f,s=25,step=.05):
    e=time.time()+s
    while time.time()<e:
        try:
            v=f()
            if v: return v
        except Exception: pass
        time.sleep(step)
rd=lambda p:open(p,encoding='utf-8-sig',newline='').read()
def wr(p,t): open(p,'w',encoding='utf-8-sig',newline='').write(t)
def install_hub(repo,S):
    os.makedirs(S)
    for x in ('hub','ui-kit'): shutil.copytree(repo+'\\'+x,S+'\\'+x)
    for x in ('tool.json','Run-Hub.bat'): shutil.copy(repo+'\\'+x,S)
    for f in glob.glob(S+r'\hub\*.ps1'):
        t=re.sub(r'(ReleaseForceSeconds\s*=\s*)\d+',r'\g<1>0',rd(f)); wr(f,t.replace('https://github.com/',f'http://127.0.0.1:{GHP}/').replace('https://api.github.com/',f'http://127.0.0.1:{GHP}/api/').replace("Scheme -ne 'https'","Scheme -ne 'http'").replace("'^Dev-Toolbox$'","'^Dev-Toolbox-hubtest$'").replace("'^(Dev-Toolbox|","'^(Dev-Toolbox-hubtest|"))
procs=[]
def start_hub(S,D,port=PORT):
    for x in ('lad','dt','tmp'): os.makedirs(T+'\\'+x,exist_ok=True)
    env=dict(os.environ,LOCALAPPDATA=T+r'\lad',DEVTOOLBOX_DATA=T+r'\dt',DEVTOOLBOX_PYTHON=sys.executable,TEMP=T+r'\tmp',TMP=T+r'\tmp')
    os.makedirs(D,exist_ok=True)
    p=subprocess.Popen(['powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-File',S+r'\hub\Hub-Web.ps1','-Port',str(port),'-Force','-InstallationRoot',S,'-DataDir',D],env=env,creationflags=0x08000000,stdout=open(D+'.out','ab'),stderr=open(D+'.err','ab')); procs.append(p); return p
def cleanup():
    mark='*\\hubtest-'+MODE+TAG+'\\*'
    q=subprocess.run(['powershell.exe','-NoProfile','-Command',f"Get-CimInstance Win32_Process | ? {{ $_.CommandLine -like '{mark}' -and $_.ProcessId -ne $PID }} | % {{ $_.ProcessId }}"],capture_output=True,text=True).stdout.split()
    for x in {*q,*[str(p.pid) for p in procs if p.poll() is None]}: subprocess.run(['taskkill','/T','/F','/PID',x],capture_output=True)
    print('cleaned test processes',q)
    for f in glob.glob(T+r'\*.err')+glob.glob(T+r'\data\jobs\hub-*.err'):
        x=open(f,errors='replace').read().strip(); x and print(f,x[-800:])

# ================= 工作記錄 =================
def activity():
    now=time.strftime('%Y-%m-%d %H:%M:%S')
    rows={'fetch':{'id':1,'kind':'fetch','state':'Done','endedAt':now,'meta':{'repoA':'D:\\r\\a','repoB':'D:\\r\\b','prune':True,'recurse':False}},
        'worktree':{'id':2,'kind':'worktree','state':'Done','endedAt':now,'meta':{'source':'D:\\r\\a','parent':'D:\\w','folder':'a-x','branch':'x','target':'D:\\w\\a-x'}},
        'sync-apply':{'id':3,'kind':'sync-apply','state':'Failed','endedAt':now,'meta':{'src':'D:\\r\\a','dsts':['D:\\r\\b','D:\\r\\c']}}}
    hist=T+r'\dt\git-ref-manager\history.jsonl'; os.makedirs(os.path.dirname(hist))
    for k,(label,repo) in enumerate([('新版',sys.argv[2])]+([('舊版',sys.argv[3])] if len(sys.argv)>3 else [])):
        S=T+f'\\inst{k}'; h=f'http://127.0.0.1:{PORT+5+k}'; install_hub(repo,S); start_hub(S,T+f'\\data{k}',PORT+5+k)
        ck(label+' 啟動',until(lambda:req('/api/health',h=h)['ok'],40)); res={}
        for name,ks in (('全部',list(rows)),('只有 fetch',['fetch']),('只有 worktree',['worktree']),('只有 sync-apply',['sync-apply'])):
            open(hist,'w',encoding='utf-8').write(''.join(json.dumps(rows[x])+'\n' for x in ks)); time.sleep(.3)
            r=res[name]=req('/api/activity?limit=40',h=h); print('   ',label,name,'->',r.get('_status',200),json.dumps(r,ensure_ascii=False)[:900],flush=True)
        if label=='新版':
            a=res['全部']; ck('三筆都讀得到',a.get('ok') and a['today']['total']==3 and a['today']['fail']==1,a.get('today'))
            ck('標題',{x['title'] for x in a.get('result',[])}=={'抓取遠端','建工作樹：x','本地同步：a → b 等 2 個'} and len(a['result'])==3,[x['title'] for x in a.get('result',[])])
            for n in ('只有 fetch','只有 worktree'): ck(n,res[n].get('ok') and res[n]['today']['total']==1 and res[n]['today']['fail']==0,res[n].get('today'))
        else: ck('舊版重現錯誤',all(res[n].get('_status',200)>=400 or not res[n].get('ok') for n in ('只有 fetch','只有 worktree','全部')),{n:res[n].get('_status',200) for n in res})

# ================= 假的工具與 GitHub =================
FAKE='''
import sys,os,json,time
from http.server import *
D=os.path.dirname(os.path.abspath(__file__)); C=json.load(open(D+'/cfg.json')); M=json.load(open(D+'/tool.json'))
class H(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(s,*a): pass
    def r(s,o):
        b=json.dumps(o).encode(); s.send_response(200); s.send_header('Content-Type','application/json'); s.send_header('Content-Length',str(len(b))); s.command=='POST' and s.send_header('Connection','close'); s.end_headers(); s.wfile.write(b)
    def do_GET(s):
        p=s.path.split('?')[0]
        if p=='/api/health': s.r({'ok':not C.get('bad'),'id':M['id'],'version':M['version'],'pid':os.getpid()})
        elif p=='/': b=b'<!doctype html><title>t</title>tool'; s.send_response(200); s.send_header('Content-Type','text/html'); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b)
        elif p=='/api/jobs' and M['id']=='git-ref-manager': s.send_error(404)
        else: s.r({'ok':True})
    def do_POST(s):
        s.rfile.read(int(s.headers.get('Content-Length') or 0)); s.r({'ok':True}); s.wfile.flush()
        time.sleep(C.get('slowstop',0)); os._exit(0)
p=int(M['web']['defaultPort']); s=ThreadingHTTPServer(('127.0.0.1',p),H); print(f'READY http://127.0.0.1:{p}',flush=True); s.serve_forever()
'''
P=T+r'\pkg'
def mk(d,i,v,port,cfg=None,pad=0):
    os.makedirs(d); open(d+r'\web.py','w',encoding='utf-8').write(FAKE); json.dump(cfg or {},open(d+r'\cfg.json','w'))
    json.dump({'specVersion':1,'kind':'tool','id':i,'name':i,'version':v,'runtime':{'kind':'python','min':'3.11'},'web':{'entry':'web.py','defaultPort':port,'health':'/api/health'}},open(d+r'\tool.json','w'))
    if pad: open(d+r'\pad.bin','wb').write(random.Random(1).randbytes(pad))
def z(src,name,files=0):
    os.makedirs(P,exist_ok=True)
    with zipfile.ZipFile(P+'\\'+name,'w') as q:
        for r,_,fs in os.walk(src):
            for x in fs: q.write(os.path.join(r,x),os.path.relpath(os.path.join(r,x),src))
        for k in range(files): q.writestr(f'many/{k//200}/{k}.txt',str(k)*20)
R={}   # GitHub repo 名稱 -> (id, 版本)
NET={'mode':'fast'}   # fast ｜ slow（KB/s）｜ stall-head ｜ stall-body
GONE=threading.Event()
man=lambda i,v: json.dumps({'version':v,'file':f'{i}-{v}.zip','minHub':'0.1.0'}).encode()
class GH(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(s,*a): pass
    def do_GET(s):
        n=s.path.split('/')[-1]
        if s.path.startswith('/ctl/'):   # 給 ui.mjs 控制下載速度
            NET['mode']=s.path.split('/')[2]; NET['rate']=int(s.path.split('/')[3]) if s.path.count('/')>2 else 0; b=b'{}'
        elif '/api/repos' in s.path:
            r=s.path.split('/')[4]; o=[]
            if r in R:
                i,v=R[r]; q=open(P+f'\\{i}-{v}.zip','rb').read(); m=man(i,v); h=lambda b:'sha256:'+hashlib.sha256(b).hexdigest()
                o=[{'tag_name':'v'+v,'draft':False,'prerelease':False,'body':'x','html_url':'','published_at':'2026-12-01T00:00:00Z','assets':[{'name':f'{i}-{v}.zip','state':'uploaded','size':len(q),'digest':h(q)},{'name':f'{i}-{v}.update.json','state':'uploaded','size':len(m),'digest':h(m)}]}]
            b=json.dumps(o).encode()
        elif n.endswith('.json'): i,v=[x for x in R.values() if n.startswith(x[0])][0]; b=man(i,v)
        else: return s.package(n)
        s.send_response(200); s.send_header('Content-Type','application/json'); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b)
    def package(s,n):
        b=open(P+'\\'+n,'rb').read(); m=NET['mode']; NET['hits']=NET.get('hits',0)+1
        if m=='stall-head': GONE.wait(120); return
        s.send_response(200); s.send_header('Content-Length',str(len(b))); s.end_headers()
        try:
            if m=='stall-body': s.wfile.write(b[:len(b)//3]); s.wfile.flush(); GONE.wait(120); s.close_connection=True; return
            c=max(4096,int(NET.get('rate') or 400)*1024//10)
            for k in range(0,len(b),c):
                s.wfile.write(b[k:k+c]); NET['mode']=='slow' and time.sleep(.1)
        except OSError: s.close_connection=True
def gh():
    x=ThreadingHTTPServer(('127.0.0.1',GHP),GH); x.daemon_threads=True; x.handle_error=lambda *a:None
    threading.Thread(target=x.serve_forever,daemon=True).start()
def slow(kb=400): NET.update(mode='slow',rate=kb)
def fast(): NET.update(mode='fast')
tools=lambda:req('/api/tools')['tools']
def tool(i): return [x for x in tools() if x['id']==i][0]
prog=lambda:req('/api/tools/update/progress')
def check(i,v=None):
    r=req('/api/tools/update/check',{'id':i,'force':True})
    if v and (r.get('update') or {}).get('version')!=v: print('   check',i,str(r)[:300])
    return r
def apply(i,v): return req('/api/tools/update/apply',{'id':i,'version':v,'restart':True})
def job(s=90):
    j=until(lambda:(lambda j:j if j and j['state']!='running' else None)(prog()['job']),s); return j or {'state':'TIMEOUT',**(prog()['job'] or {})}
def queue(s=120):
    q=until(lambda:(lambda q:q if q and not q['running'] else None)(prog()['queue']),s,.1); return q or prog()['queue']
cancel=lambda w:req('/api/tools/update/cancel',{'work':w})
def lock_free(p):
    if not os.path.exists(p): return True
    k=ctypes.WinDLL('kernel32',use_last_error=True); k.CreateFileW.restype=ctypes.c_void_p
    h=k.CreateFileW(p,0xC0000000,0,None,3,0,None)
    if h in (None,ctypes.c_void_p(-1).value): return False
    k.CloseHandle(ctypes.c_void_p(h)); return True
def leftovers(i):
    d=f'{T}\\inst\\updates\\{i}'; return glob.glob(T+r'\tmp\dev-toolbox-dl-*.zip')+glob.glob(d+r'\.stage-*')+([] if lock_free(d+r'\update.lock') else ['update.lock 被占用'])
def versions(i): return sorted(x for x in (os.listdir(f'{T}\\inst\\updates\\{i}') if os.path.exists(f'{T}\\inst\\updates\\{i}') else []) if re.match(r'\d',x))
class Watch:   # 期間 /api/health 與 /api/tools 最長等多久
    def __enter__(s):
        s.m={'health':0,'tools':0}; s.go=True
        def w(k):
            while s.go:
                a=time.time()
                try: req('/api/'+k)
                except Exception: pass
                s.m[k]=max(s.m[k],time.time()-a); time.sleep(.05)
        s.t=[threading.Thread(target=w,args=(k,)) for k in s.m]; [x.start() for x in s.t]; return s
    def __exit__(s,*a): s.go=False; [x.join() for x in s.t]; s.m={k:round(v*1000) for k,v in s.m.items()}
GRM,BR,CF,AC,SE='git-ref-manager','build-runner','code-flow','agents-cfg-manager','script-editor'
REPONAME={GRM:GRM,BR:BR,CF:CF,AC:'cfg-manager',SE:SE,'dev-toolbox':'Dev-Toolbox'}
def package(i,v,**kw):
    files=kw.pop('files',0); mk(f'{P}\\src-{i}-{v}',i,v,kw.pop('port',0),**kw); z(f'{P}\\src-{i}-{v}',f'{i}-{v}.zip',files)
def offer(i,v): R[REPONAME[i]]=(i,v)
def setup():
    S=T+r'\inst'; install_hub(sys.argv[2],S); p=lambda k:BASE+10+k
    mk(S+r'\tools\Build-Runner',BR,'0.1.0',p(0)); mk(S+r'\tools\Code-Flow',CF,'0.1.0',p(1)); mk(S+r'\tools\Script-Editor',SE,'0.1.0',p(4),{'slowstop':3})
    package(BR,'0.2.0',port=p(0),pad=2500000); MODE=='extract' and package(BR,'0.3.0',port=p(0),files=6000); package(BR,'0.4.0',port=p(0),cfg={'bad':1})
    package(SE,'0.2.0',port=p(4))
    package(GRM,'0.0.9',port=p(2),pad=1500000); package(AC,'0.0.9',port=p(3),pad=1500000)
    shutil.copytree(S,P+r'\hub'); shutil.rmtree(P+r'\hub\tools'); j=json.loads(rd(P+r'\hub\tool.json')); j['version']='9.9.9'; json.dump(j,open(P+r'\hub\tool.json','w'))
    open(P+r'\hub\pad.bin','wb').write(random.Random(2).randbytes(2500000)); z(P+r'\hub','dev-toolbox-9.9.9.zip')
    offer(BR,'0.2.0'); offer(SE,'0.2.0'); offer(GRM,'0.0.9'); offer(AC,'0.0.9'); offer('dev-toolbox','9.9.9')
    gh(); start_hub(S,T+r'\data'); ck('啟動',until(lambda:req('/api/health')['ok'],40)); ck('功能旗標','install-cancel' in req('/api/health')['features'])

# ================= 安裝與取消 =================
pid=lambda i=BR:(tool(i)['running'] or {}).get('pid')
def begin(): setup(); r=req('/api/tools/start',{'id':BR}); ck('啟動 build-runner',r.get('ok'),r)
def download():
    begin()
    # C1 下載途中取消；C6 期間照常回應、其他工具能啟動
    p0=pid(); check(BR,'0.2.0'); slow(300); r=apply(BR,'0.2.0'); w=r['job']['id']
    with Watch() as wt:
        j=until(lambda:(lambda j:j if j['received']>200000 else None)(prog()['job'])); ck('下載中可以取消',j and j['stage']=='download' and j['canCancel'],j)
        a=time.time(); s=req('/api/tools/start',{'id':CF}); ck('下載期間啟動別的工具',s.get('ok') and prog()['job']['stage']=='download',(round(time.time()-a,1),s))
        ck('下載期間更新中的工具照常',req('/api/health',h=f'http://127.0.0.1:{BASE+10}')['version']=='0.1.0')
        ck('錯的 work 不能取消',cancel('nope').get('error',{}).get('code')=='NOT_RUNNING')
        a=time.time(); r=cancel(w); j=job(20); dt=round(time.time()-a,2)
    ck('C1 下載途中取消',r.get('ok') and j['state']=='canceled' and dt<3,(dt,j)); ck('C1 版本和 pid 不變',tool(BR)['version']=='0.1.0' and pid()==p0,(tool(BR)['version'],p0,pid())); ck('C1 沒有殘留',not leftovers(BR) and not versions(BR),(leftovers(BR),versions(BR)))
    ck('C6 期間照常回應',max(wt.m.values())<500,wt.m); ck('結束後取消',cancel(w).get('error',{}).get('code')=='NOT_RUNNING')
    # C4 連線停住
    for m in ('stall-head','stall-body'):
        check(BR,'0.2.0'); NET['mode']=m; n=NET.get('hits',0); r=apply(BR,'0.2.0'); until(lambda:NET.get('hits',0)>n); time.sleep(1.5); g=prog()['job']
        with Watch() as wt:
            a=time.time(); r=cancel(r['job']['id']); j=job(25); dt=round(time.time()-a,2)
        ck(f'C4 {m} 取消',j['state']=='canceled' and dt<5,(f'{dt} 秒',f"取消前收到 {g['received']}",j)); ck(f'C4 {m} 沒有殘留',not leftovers(BR),leftovers(BR)); ck(f'C4 {m} 期間照常回應',max(wt.m.values())<500,wt.m)
        if j['state']=='running': GONE.set(); a=time.time(); j=job(60); print('   伺服器斷線後才結束',round(time.time()-a,1),j['state'],flush=True); GONE.clear()
    fast()
    # 取消之後再更新要成功
    again(p0)
def again(p0):
    offer(BR,'0.2.0'); check(BR,'0.2.0'); r=apply(BR,'0.2.0'); j=job(); ck('取消後再更新成功',j['state']=='done' and tool(BR)['version']=='0.2.0' and pid() and pid()!=p0,(j,tool(BR)['version'])); ck('更新後沒有殘留',not leftovers(BR),leftovers(BR))
def extract():
    # C2 解壓階段取消
    begin(); p0=pid()
    offer(BR,'0.3.0'); check(BR,'0.3.0'); r=apply(BR,'0.3.0'); g=until(lambda:(lambda j:j if j['stage']=='install' and glob.glob(T+r'\inst\updates\build-runner\.stage-*\payload\many') else None)(prog()['job']),40,.02); n=sum(len(f) for _,_,f in os.walk(T+r'\inst\updates\build-runner'))
    a=time.time(); c=cancel(r['job']['id']); j=job(60); ck('C2 解壓階段可以取消',g and g['canCancel'] and c.get('ok'),(g,f'已解壓約 {n} 檔')); ck('C2 取消',j['state']=='canceled',(round(time.time()-a,2),j)); ck('C2 沒有殘留',not leftovers(BR) and not versions(BR),(leftovers(BR),versions(BR))); ck('C2 版本和 pid 不變',tool(BR)['version']=='0.1.0' and pid()==p0)
    again(p0)
    # C3 開始停止工具後取消
    r=req('/api/tools/start',{'id':SE}); ck('啟動 script-editor',r.get('ok'),r); sp=pid(SE); check(SE,'0.2.0'); r=apply(SE,'0.2.0')
    g=until(lambda:(lambda j:j if j['stage']=='install' and not j['canCancel'] else None)(prog()['job']),30,.02); c=cancel(r['job']['id']); mid=prog()['job']; j=job(40)
    ck('C3 替換檔案時不能取消',g and c.get('error',{}).get('code')=='CANNOT_CANCEL' and mid['state']=='running',(c,mid)); ck('C3 更新照常完成',j['state']=='done' and tool(SE)['version']=='0.2.0' and pid(SE) and pid(SE)!=sp,(j,tool(SE)['version']))
    # C8 新版起不來：改回原本的版本
    offer(BR,'0.4.0'); check(BR,'0.4.0'); r=apply(BR,'0.4.0'); j=job(60); ck('C8 健康檢查失敗改回原版',j['state']=='failed' and tool(BR)['version']=='0.2.0' and pid() and versions(BR)==['0.2.0'],(j['error'],tool(BR)['version'],versions(BR))); ck('C8 沒有殘留',not leftovers(BR),leftovers(BR))
def batch():
    # C5 一次安裝多個
    setup()
    ck('C5 還沒安裝',all(tool(i)['source']=='catalog' and not tool(i)['installed'] for i in (GRM,AC)))
    items=[{'id':GRM,'version':'0.0.9'},{'id':AC,'version':'0.0.9'}]
    for i in (GRM,AC): check(i,'0.0.9')
    slow(500); r=req('/api/tools/update/all',{'items':items}); seen=[]
    def st():
        q=prog()['queue']; s=[x['state'] for x in q['rows']]; seen and seen[-1]==s or seen.append(s); return not q['running']
    until(st,90); ck('C5 依序完成',r.get('ok') and seen[-1]==['done','done'] and not any(s[1] in ('run','check') and s[0]!='done' for s in seen),seen); ck('C5 已安裝',all(tool(i)['installed'] and tool(i)['version']=='0.0.9' for i in (GRM,AC))); r=req('/api/tools/start',{'id':GRM}); ck('C5 裝好的可以啟動',r.get('ok'),r); ck('C5 沒有殘留',not leftovers(GRM) and not leftovers(AC))
    for label,when in (('下載中',.8),('替換檔案時',None)):
        for i in (GRM,AC):
            req('/api/tools/stop',{'id':i}); until(lambda:not tool(i)['running'],10); shutil.rmtree(f'{T}\\inst\\updates\\{i}',ignore_errors=True)
            shutil.rmtree(f'{T}\\inst\\updates\\{i}',ignore_errors=True)
        ck(f'C5 {label} 移除後回到未安裝',until(lambda:all(not tool(i)['installed'] for i in (GRM,AC)),10)); [check(i,'0.0.9') for i in (GRM,AC)]
        if when is None: fast()
        r=req('/api/tools/update/all',{'items':items}); qid=(r.get('queue') or {}).get('id')
        if when: time.sleep(when)
        else: until(lambda:(lambda j:j and j['stage']=='install' and not j['canCancel'])(prog()['job']),20,.005)
        c=cancel(qid); q=queue(60); s=[x['state'] for x in q['rows']]; ok=s[1]=='cancel' and s[0] in (('cancel',) if when else ('cancel','done'))
        ck(f'C5 {label}以 queue.id 取消',c.get('ok') and ok,(s,c.get('error'))); ck(f'C5 {label}取消後安裝狀態一致',tool(GRM)['installed']==(s[0]=='done') and not tool(AC)['installed'],s); ck(f'C5 {label}沒有殘留',not leftovers(GRM) and not leftovers(AC),leftovers(GRM)+leftovers(AC)); slow(500)
def hubself():
    # C7 Hub 自己的更新
    setup(); req('/api/settings',{'keepTools':True}); req('/api/tools/start',{'id':BR})
    old=json.loads(rd(T+r'\data\hub.json')); check('dev-toolbox','9.9.9'); slow(300); r=apply('dev-toolbox','9.9.9'); until(lambda:prog()['job']['received']>200000); c=cancel(r['job']['id']); j=job(20); h=req('/api/health')
    ck('C7 Hub 更新取消',c.get('ok') and j['state']=='canceled' and h['pid']==old['pid'] and h['version']!='9.9.9',(j,h['version'])); ck('C7 沒有殘留',not leftovers('dev-toolbox') and not versions('dev-toolbox'),leftovers('dev-toolbox'))
    fast(); check('dev-toolbox','9.9.9'); keep=pid(); r=apply('dev-toolbox','9.9.9'); n=until(lambda:(lambda x:x if x['version']=='9.9.9' and x['pid']!=old['pid'] else None)(req('/api/health')),60,.3)
    ck('C7 不取消時更新成功',n,(old,n)); ck('C7 工具繼續執行',until(lambda:pid()==keep,10),(keep,pid()))

def ui():
    setup(); req('/api/tools/start',{'id':BR}); slow(250)
    sys.stdout.flush(); r=subprocess.run(['node',HERE+r'\update_ui_test.mjs',H,f'http://127.0.0.1:{GHP}',T],timeout=300,capture_output=True); o=r.stdout.decode('utf-8','replace')+r.stderr.decode('utf-8','replace'); print(o); r.returncode and bad.append('介面測試中斷')
    bad.extend(l[5:] for l in o.splitlines() if l.startswith('FAIL '))
try: {'activity':activity,'download':download,'extract':extract,'batch':batch,'hubself':hubself,'ui':ui}[MODE]()
finally: cleanup()
print('FAILED:',bad); sys.exit(bool(bad))
