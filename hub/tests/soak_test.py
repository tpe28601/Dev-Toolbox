"""長時間執行與隨機中斷。用法：python soak_test.py [PowerShell 執行檔] [--minutes 分鐘] [--kills 次數] [--seed 數字]

test_long_run：反覆啟動、停止、切換版本、讓工具意外結束或沒有回應，同時像頁面一樣一直讀狀態；檢查記憶體、控制代碼和回應時間。
test_random_kills：安裝或切換版本時隨機強制結束 Hub，重新啟動後版本要完整、工具要能啟動。
"""
import argparse
import ctypes
import glob
import hashlib
import io
import json
import os
import random
import socket
import statistics
import subprocess
import sys
import threading
import time
import unittest
import urllib.request
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

parser = argparse.ArgumentParser()
parser.add_argument('--minutes', type=float, default=5)
parser.add_argument('--kills', type=int, default=20)
parser.add_argument('--seed', type=int, default=1)
OPTIONS, rest = parser.parse_known_args()
sys.argv[1:] = rest

from hub_fixture import HubTestCase  # noqa: E402  它會從 sys.argv 取走 PowerShell 執行檔

ID = 'build-runner'
WINDOWS = os.name == 'nt'


def usage(pid):
    """回傳（私有記憶體 MB，控制代碼數）。"""
    if not WINDOWS:
        with open(f'/proc/{pid}/status') as f:
            memory = next(int(line.split()[1]) for line in f if line.startswith('RssAnon'))
        return memory / 1024, len(os.listdir(f'/proc/{pid}/fd'))

    class Counters(ctypes.Structure):
        _fields_ = [('cb', ctypes.c_ulong), ('PageFaultCount', ctypes.c_ulong)] + [(n, ctypes.c_size_t) for n in (
            'PeakWorkingSetSize', 'WorkingSetSize', 'QuotaPeakPagedPoolUsage', 'QuotaPagedPoolUsage', 'QuotaPeakNonPagedPoolUsage',
            'QuotaNonPagedPoolUsage', 'PagefileUsage', 'PeakPagefileUsage', 'PrivateUsage')]
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    kernel.OpenProcess.restype = ctypes.c_void_p
    handle = ctypes.c_void_p(kernel.OpenProcess(0x1000 | 0x0010, False, pid))
    if not handle:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        counters, handles = Counters(), ctypes.c_ulong()
        counters.cb = ctypes.sizeof(counters)
        if not kernel.K32GetProcessMemoryInfo(handle, ctypes.byref(counters), counters.cb) or not kernel.GetProcessHandleCount(handle, ctypes.byref(handles)):
            raise ctypes.WinError(ctypes.get_last_error())
        return counters.PrivateUsage / 1048576, handles.value
    finally:
        kernel.CloseHandle(handle)


class Soak(HubTestCase):
    def setUp(self):
        super().setUp()
        self.random = random.Random(OPTIONS.seed)
        temp = os.path.join(self.root, 'tmp')
        os.makedirs(temp)
        self.env.update(TEMP=temp, TMP=temp, TMPDIR=temp)
        self.temp = temp
        self.store = os.path.join(self.inst, 'updates', ID)
        self.tool_port = self.add_tool(ID, 'tools/Build-Runner', '0.1.0')
        self.package = self.pack('0.2.0')
        self.serve_releases()

    def pack(self, version):
        """和內附的假工具相同、只有版本不同的套件；多放一些檔案，讓解壓和搬移花一點時間。"""
        source = os.path.join(self.inst, 'tools', 'Build-Runner')
        data = io.BytesIO()
        with zipfile.ZipFile(data, 'w') as z:
            for name in os.listdir(source):
                with open(os.path.join(source, name), encoding='utf-8') as f:
                    text = f.read()
                if name == 'tool.json':
                    text = json.dumps(dict(json.loads(text), version=version))
                z.writestr(name, text)
            for i in range(400):
                z.writestr(f'many/{i}.txt', str(i) * 200)
        return data.getvalue()

    def serve_releases(self):
        package, name = self.package, f'{ID}-0.2.0'
        manifest = json.dumps({'version': '0.2.0', 'file': name + '.zip', 'minHub': '0.1.0'}).encode()

        class GitHub(BaseHTTPRequestHandler):
            protocol_version = 'HTTP/1.1'

            def log_message(self, *args):
                pass

            def do_GET(self):
                if self.path.endswith('.zip'):
                    body = package
                elif self.path.endswith('.json'):
                    body = manifest
                elif f'/{ID}/' in self.path:
                    assets = [{'name': n, 'state': 'uploaded', 'size': len(b), 'digest': 'sha256:' + hashlib.sha256(b).hexdigest()}
                              for n, b in ((name + '.zip', package), (name + '.update.json', manifest))]
                    body = json.dumps([{'tag_name': 'v0.2.0', 'draft': False, 'prerelease': False, 'body': '', 'html_url': '',
                                        'published_at': '2026-12-25T00:00:00Z', 'assets': assets}]).encode()
                else:
                    body = b'[]'
                self.send_response(200)
                self.send_header('Content-Length', str(len(body)))
                self.end_headers()
                self.wfile.write(body)
        github = ThreadingHTTPServer(('127.0.0.1', 0), GitHub)
        threading.Thread(target=github.serve_forever, daemon=True).start()
        self.addCleanup(github.server_close)
        self.addCleanup(github.shutdown)
        base = f'http://127.0.0.1:{github.server_port}'
        for path in glob.glob(os.path.join(self.inst, 'hub', '*.ps1')):
            with open(path, encoding='utf-8-sig', newline='') as f:
                text = f.read()
            text = text.replace('https://api.github.com/', base + '/api/').replace('https://github.com/', base + '/').replace("Scheme -ne 'https'", "Scheme -ne 'http'")
            with open(path, 'w', encoding='utf-8-sig', newline='') as f:
                f.write(text)

    def add_collector(self):
        """在複製出來的 Hub 主迴圈加一段：出現 collect 檔案時強制回收記憶體。等著回收的不算沒釋放，只看回收後還留著的。"""
        path, self.collect_file = os.path.join(self.inst, 'hub', 'Hub-Web.ps1'), os.path.join(self.root, 'collect')
        with open(path, encoding='utf-8-sig', newline='') as f:
            text = f.read()
        last_step = '        Step-PythonChecks\r\n    }'
        self.assertEqual(text.count(last_step), 1)
        text = text.replace(last_step, "        Step-PythonChecks\r\n        if ([IO.File]::Exists('%s')) { foreach ($i in 1..3) { [GC]::Collect(); [GC]::WaitForPendingFinalizers() }; "
                            "[IO.File]::Delete('%s') }\r\n    }" % (self.collect_file, self.collect_file))
        with open(path, 'w', encoding='utf-8-sig', newline='') as f:
            f.write(text)

    def collect(self):
        open(self.collect_file, 'w').close()
        self.assertTrue(self.until(lambda: not os.path.exists(self.collect_file), 30))
        return usage(self.hub.pid)

    def ok(self, path, data=None):
        answer = self.post(path, data)
        self.assertTrue(answer.get('ok'), (path, data, answer))
        return answer

    def begin_install(self):
        self.assertEqual((self.ok('/api/tools/update/check', {'id': ID, 'force': True}).get('update') or {}).get('version'), '0.2.0')
        self.ok('/api/tools/update/apply', {'id': ID, 'version': '0.2.0', 'restart': True})

    def begin_switch(self, version):
        self.ok('/api/tools/update/pick', {'id': ID, 'version': version})
        self.ok('/api/tools/update/apply', {'id': ID, 'version': version, 'pick': True, 'restart': True})

    def finish(self):
        job = self.until(lambda: (lambda j: j if j['state'] != 'running' else None)(self.get('/api/tools/update/progress')['job']), 60)
        self.assertEqual((job or {}).get('state'), 'done', job)

    def tool_pid(self):
        with socket.socket() as s:
            s.settimeout(1)
            if s.connect_ex(('127.0.0.1', self.tool_port)):
                return None
        with urllib.request.urlopen(f'http://127.0.0.1:{self.tool_port}/api/health', timeout=5) as r:
            return json.load(r)['pid']

    def kill_tool(self):
        """直接結束假工具（一定是這個測試啟動的，port 是隨機挑的）。"""
        def ask():
            try:
                return (self.tool_pid(),)
            except OSError:   # Windows 上偶爾會被重設連線，再問一次
                return None
        answer = self.until(ask, 10)
        self.assertTrue(answer, '假工具沒有回應，無法結束')
        pid = answer[0]
        if pid:
            os.kill(pid, 9)
            self.until(lambda: self.port_closed(), 10)

    def port_closed(self):
        with socket.socket() as s:
            s.settimeout(1)
            return s.connect_ex(('127.0.0.1', self.tool_port)) != 0

    def leftovers(self):
        return [x for x in (os.listdir(self.store) if os.path.isdir(self.store) else []) if x.startswith('.stage') or x == 'previous.txt']

    def temp_files(self):
        return [x for x in os.listdir(self.temp) if x.startswith('dev-toolbox-')]

    # ---------------- 長時間執行 ----------------
    def test_long_run(self):
        self.add_collector()
        self.start_hub()
        stop, waits, samples, failures = threading.Event(), [], [], []

        def page():   # 頁面每 5 秒讀一次；這裡讀得更密，放大時間久了才會出現的問題
            while not stop.wait(.2):
                for path in ('/api/health', '/api/tools?page=1', '/api/activity?limit=40', '/api/tools/update/progress'):
                    started = time.time()
                    try:
                        self.get(path)
                    except Exception as e:
                        failures.append(f'{path}: {e!r}')
                    waits.append((time.time() - started, path))

        def drop():   # 送出要求後馬上斷線
            with socket.socket() as s:
                s.connect(('127.0.0.1', self.port))
                s.sendall(f'GET /ui/app.js HTTP/1.1\r\nHost: 127.0.0.1:{self.port}\r\n\r\n'.encode())

        def restart():
            self.ok('/api/tools/start', {'id': ID})
            self.ok('/api/tools/stop', {'id': ID})

        def crash():
            self.ok('/api/tools/start', {'id': ID})
            self.kill_tool()
            self.assertTrue(self.until(lambda: not self.tool(ID)['running']))

        def install_and_back():
            self.ok('/api/tools/start', {'id': ID})
            self.begin_install()
            self.finish()
            self.assertEqual(self.tool(ID)['version'], '0.2.0')
            self.begin_switch('0.1.0')
            self.finish()
            self.assertEqual((self.tool(ID)['version'], self.leftovers()), ('0.1.0', []))
            self.ok('/api/tools/stop', {'id': ID})

        def silent():
            data = os.path.join(self.tool_data, ID)
            os.makedirs(data, exist_ok=True)
            with socket.socket() as s:
                if not WINDOWS:   # Linux 要這樣才能馬上重用 port；Windows 不用，而且意思不同
                    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                s.bind(('127.0.0.1', self.tool_port))
                s.listen(50)
                self.assertTrue(self.until(lambda: self.tool(ID)['unanswered']))
                answer = self.post('/api/tools/library', {'action': 'clearData', 'id': ID, 'confirm': True, 'path': data})
                self.assertEqual(answer['error']['code'], 'TOOL_UNKNOWN')
            self.assertTrue(self.until(lambda: not self.tool(ID)['unanswered']))
            self.ok('/api/tools/library', {'action': 'clearData', 'id': ID, 'confirm': True, 'path': data})

        def settings():
            self.ok('/api/python/check', {'path': sys.executable})
            self.ok('/api/settings', {'notify': bool(self.random.getrandbits(1))})
            self.ok('/api/tools/jobs/refresh')

        steps = (drop, restart, crash, install_and_back, silent, settings)
        counts = dict.fromkeys((s.__name__ for s in steps), 0)
        thread = threading.Thread(target=page)
        thread.start()
        begin = time.time()
        end, next_sample = begin + OPTIONS.minutes * 60, begin
        try:
            while time.time() < end:
                step = self.random.choice(steps)
                try:
                    step()
                except BaseException:
                    print(f'    失敗的步驟：{step.__name__}，第 {(time.time() - begin) / 60:.1f} 分鐘，已完成 {counts}', file=sys.stderr)
                    raise
                counts[step.__name__] += 1
                if time.time() >= next_sample:
                    before, (memory, handles) = usage(self.hub.pid), self.collect()
                    samples.append((memory, handles))
                    print(f'    {(time.time() - begin) / 60:6.1f} 分鐘  {memory:6.1f} MB  {handles} 個控制代碼（回收前 {before[0]:.1f} MB、{before[1]} 個）  {len(waits)} 次要求', file=sys.stderr, flush=True)
                    next_sample = time.time() + OPTIONS.minutes * 60 / 20
        finally:
            stop.set()
            thread.join()
        times = sorted(w for w, _ in waits)
        slowest = sorted(waits, reverse=True)[:5]
        print(f'    步驟：{counts}\n    回應時間：中位數 {statistics.median(times) * 1000:.0f} ms、99% {times[int(len(times) * .99)] * 1000:.0f} ms；'
              f'最久 {[(round(w * 1000), p) for w, p in slowest]}', file=sys.stderr)
        self.assertEqual(failures, [])
        # 剛開始載入程式會長大，所以不看前兩筆。執行緒的控制代碼要過一陣子才會一次放掉，數量忽高忽低，所以比較前後兩半的最低點
        half = (len(samples) - 2) // 2
        if half >= 6:
            early, late = samples[2:2 + half], samples[-half:]
            memory, handles = (min(s[i] for s in late) - min(s[i] for s in early) for i in (0, 1))
            print(f'    後段比前段多：{memory:.1f} MB、{handles:.0f} 個控制代碼', file=sys.stderr)
            if WINDOWS:   # PowerShell 7 每個 runspace 會留下約 0.35 MB，Hub 用的 5.1 不會
                self.assertLess(memory, 30)
            self.assertLess(handles, 100)
        self.assertTrue(self.ok('/api/shutdown'))
        self.hub.wait(20)
        self.assertTrue(self.until(self.port_closed))
        self.assertEqual(self.temp_files(), [])

    # ---------------- 隨機中斷 ----------------
    def test_random_kills(self):
        self.start_hub()
        results = {}
        for n in range(OPTIONS.kills):
            install = not os.path.isdir(os.path.join(self.store, '0.2.0')) or self.random.random() < .5
            running = self.random.random() < .5
            if running:
                self.ok('/api/tools/start', {'id': ID})
            old = self.tool(ID)['version']
            if old == '0.2.0':
                install, new = False, '0.1.0'
            else:
                new = '0.2.0'
            self.begin_install() if install else self.begin_switch(new)
            # 後半段在讀到「正在替換檔案」之後才結束，集中在切換的那一小段
            if n % 2:
                self.until(lambda: self.get('/api/tools/update/progress')['job']['stage'] != 'download', 20)
                delay = self.random.uniform(0, .6)
            else:
                delay = self.random.uniform(0, 2.5 if running else 1.2)
            time.sleep(delay)
            self.hub.kill()
            self.hub.wait()
            self.reader.join(1)
            self.kill_tool()   # 真的工具會跟著 Hub 結束，假工具不會
            where = f'第 {n + 1} 次：{"安裝" if install else "切換"} {old} → {new}，工具{"執行中" if running else "未啟動"}，{delay:.2f} 秒後中斷'
            self.reader.join(5)
            self.hub.stdout.close()
            self.start_hub()
            tool = self.tool(ID)
            with self.subTest(where):
                self.assertIn(tool['version'], (old, new))
                self.assertTrue(self.until(lambda: not self.leftovers()), self.leftovers())
                self.ok('/api/tools/start', {'id': ID})
                self.assertEqual(self.tool(ID)['version'], tool['version'])
                self.ok('/api/tools/stop', {'id': ID})
            results[(old, tool['version'])] = results.get((old, tool['version']), 0) + 1
        print('    ' + '、'.join(f'{a}→{b if a != b else "改回／未切換"}：{c} 次' for (a, b), c in sorted(results.items())), file=sys.stderr)

if __name__ == '__main__':
    unittest.main(verbosity=2)
