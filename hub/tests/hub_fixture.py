"""測試共用：把 Hub 複製到暫存資料夾執行，不碰正在使用的 Hub、工具與資料。"""
import http.client
import itertools
import json
import os
import random
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
# 第一個參數可以指定 PowerShell 執行檔
SHELL = sys.argv.pop(1) if len(sys.argv) > 1 and re.search('powershell|pwsh', sys.argv[1]) else 'powershell.exe'

FAKE_TOOL = '''
import json, os, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
here = os.path.dirname(os.path.abspath(__file__))
manifest = json.load(open(os.path.join(here, 'tool.json')))
config = json.load(open(os.path.join(here, 'config.json')))
class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *args): pass
    def reply(self, data):
        body = json.dumps(data).encode()
        self.send_response(200)
        for name, value in config.get('headers', {}).items(): self.send_header(name, value)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def do_GET(self):
        time.sleep(config.get('delay', {}).get(self.path, 0))
        self.reply({'ok': True, 'id': manifest['id'], 'version': manifest['version'], 'pid': os.getpid()})
    def do_POST(self):
        time.sleep(config.get('delay', {}).get(self.path, 0))
        self.reply({'ok': True})
        os._exit(0)
port = manifest['web']['defaultPort']
server = ThreadingHTTPServer(('127.0.0.1', port), Handler)
print(f'READY http://127.0.0.1:{port}', flush=True)
server.serve_forever()
'''


def dynamic_ports():
    """系統會自動分配給對外連線的 port 範圍（第一個、最後一個）。"""
    if os.name != 'nt':
        with open('/proc/sys/net/ipv4/ip_local_port_range') as f:
            first, last = map(int, f.read().split())
        return first, last
    text = subprocess.run(['netsh', 'int', 'ipv4', 'show', 'dynamicport', 'tcp'], capture_output=True).stdout
    first, count = map(int, re.findall(rb':\s*(\d+)', text)[-2:])   # 文字依系統語言不同，只看數字：起始 port、數量
    return first, first + count - 1


FIRST, LAST = dynamic_ports()


def free_port():
    """避開自動分配的範圍，否則測試途中 port 可能被別的連線用掉。"""
    for attempt in itertools.count():
        port = random.randrange(10000, 65000)
        if FIRST <= port <= LAST and attempt < 1000:   # 整段都是自動分配的電腦避不開
            continue
        with socket.socket() as s:
            try:
                s.bind(('127.0.0.1', port))
                return port
            except OSError:
                pass   # 使用中，或被系統保留


class HubTestCase(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix='hubtest-')
        self.addCleanup(shutil.rmtree, self.root, True)
        self.inst = os.path.join(self.root, 'inst')
        self.tool_data = os.path.join(self.root, 'dt')
        for name in ('hub', 'ui-kit'):
            shutil.copytree(os.path.join(REPO, name), os.path.join(self.inst, name))
        for name in ('tool.json', 'Run-Hub.bat'):
            shutil.copy(os.path.join(REPO, name), self.inst)
        if os.name != 'nt':   # Linux 的 pwsh 只能當快速檢查：它沒有 -WindowStyle
            web = os.path.join(self.inst, 'hub', 'Hub-Web.ps1')
            with open(web, encoding='utf-8', newline='') as f:
                text = f.read()
            with open(web, 'w', encoding='utf-8', newline='') as f:
                f.write(text.replace('-WindowStyle Hidden -PassThru `', '-PassThru `'))
        os.makedirs(self.tool_data)
        self.env = dict(os.environ, LOCALAPPDATA=os.path.join(self.root, 'lad'), DEVTOOLBOX_DATA=self.tool_data, DEVTOOLBOX_PYTHON=sys.executable)
        os.makedirs(self.env['LOCALAPPDATA'])

    def add_tool(self, tool_id, directory, version='0.1.0', config=None, runtime='python'):
        """directory 相對於安裝資料夾，例如 tools/X（內附）或 updates/<id>/<版本>（Hub 下載的）。回傳工具的 port。"""
        path = os.path.join(self.inst, *directory.split('/'))
        os.makedirs(path)
        port = free_port()
        manifest = {'specVersion': 1, 'kind': 'tool', 'id': tool_id, 'name': tool_id, 'version': version,
                    'runtime': {'kind': runtime, 'min': '3.11'}, 'web': {'entry': 'web.py', 'defaultPort': port, 'health': '/api/health'}}
        for name, text in (('web.py', FAKE_TOOL), ('tool.json', json.dumps(manifest)), ('config.json', json.dumps(config or {}))):
            with open(os.path.join(path, name), 'w', encoding='utf-8') as f:
                f.write(text)
        return port

    def start_hub(self):
        for attempt in range(3):
            ready = self.launch_hub()
            if ready.startswith('READY') or self.hub.wait(20) != 5:   # 5：port 剛好被別的程式用掉，換一個再試
                break
        self.assertEqual(ready, f'READY http://127.0.0.1:{self.port}')   # 舊版 Hub 更新時只讀第一行

    def launch_hub(self):
        self.port = free_port()
        self.hub = subprocess.Popen(
            [SHELL, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', os.path.join(self.inst, 'hub', 'Hub-Web.ps1'),
             '-Port', str(self.port), '-Force', '-InstallationRoot', self.inst, '-DataDir', os.path.join(self.root, 'data')],
            env=self.env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.addCleanup(self.stop_hub)
        ready = self.hub.stdout.readline().decode('utf-8', 'replace').strip()
        self.output = []
        self.reader = threading.Thread(target=lambda: self.output.extend(self.hub.stdout), daemon=True)
        self.reader.start()
        return ready

    def stop_hub(self):
        if self.hub.poll() is None:
            try:
                self.post('/api/shutdown')   # 讓 Hub 自己收掉它啟動的工具
                self.hub.wait(20)
            except (OSError, subprocess.TimeoutExpired):
                self.hub.kill()
                self.hub.wait()
        self.reader.join(5)
        self.hub.stdout.close()

    def request(self, method, path, headers=None, body=None):
        c = http.client.HTTPConnection('127.0.0.1', self.port, timeout=30)
        try:
            c.request(method, path, body, headers or {})
            r = c.getresponse()
            return r.status, r.read()
        finally:
            c.close()

    def get(self, path):
        return json.loads(self.request('GET', path)[1])

    def post(self, path, data=None):
        headers = {'Content-Type': 'application/json', 'X-Toolbox-Request': '1', 'Origin': f'http://127.0.0.1:{self.port}'}
        return json.loads(self.request('POST', path, headers, json.dumps(data or {}))[1])

    def tool(self, tool_id):
        return next(t for t in self.get('/api/tools')['tools'] if t['id'] == tool_id)

    def until(self, check, seconds=15):
        end = time.time() + seconds
        while True:
            value = check()
            if value or time.time() > end:
                return value
            time.sleep(.1)
