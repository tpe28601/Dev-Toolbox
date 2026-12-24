"""用真的套件測試更新 Hub。用法：python upgrade_test.py [PowerShell 執行檔] <舊版 ZIP> <新版 ZIP>

假的 GitHub 提供新版 ZIP；只有舊版的下載網址改成指向它，新版套件原封不動。
"""
import glob
import hashlib
import json
import os
import re
import shutil
import sys
import threading
import unittest
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from hub_fixture import HubTestCase

OLD, NEW = (os.path.abspath(p) for p in (sys.argv.pop(1), sys.argv.pop(1)))
VERSION = re.search(r'dev-toolbox-(\d+\.\d+\.\d+)\.zip$', NEW).group(1)
REPO = 'tpe28601/Dev-Toolbox'


class GitHub(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *args):
        pass

    def do_GET(self):
        with open(NEW, 'rb') as f:
            package = f.read()
        name = f'dev-toolbox-{VERSION}'
        manifest = json.dumps({'version': VERSION, 'file': name + '.zip'}).encode()
        if self.path.endswith('.zip'):
            body = package
        elif self.path.endswith('.json'):
            body = manifest
        elif f'/repos/{REPO}/' in self.path:
            assets = [{'name': n, 'state': 'uploaded', 'size': len(b), 'digest': 'sha256:' + hashlib.sha256(b).hexdigest()}
                      for n, b in ((name + '.zip', package), (name + '.update.json', manifest))]
            body = json.dumps([{'tag_name': 'v' + VERSION, 'draft': False, 'prerelease': False, 'body': '', 'html_url': '',
                                'published_at': '2026-12-25T00:00:00Z', 'assets': assets}]).encode()
        else:
            body = b'[]'
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class HubUpgrade(HubTestCase):
    def test_upgrade(self):
        github = ThreadingHTTPServer(('127.0.0.1', 0), GitHub)
        threading.Thread(target=github.serve_forever, daemon=True).start()
        self.addCleanup(github.server_close)
        self.addCleanup(github.shutdown)
        shutil.rmtree(self.inst)
        with zipfile.ZipFile(OLD) as z:
            z.extractall(self.inst)
        base = f'http://127.0.0.1:{github.server_port}'
        for path in glob.glob(os.path.join(self.inst, 'hub', '*.ps1')):
            with open(path, encoding='utf-8-sig', newline='') as f:
                text = f.read()
            text = text.replace('https://api.github.com/', base + '/api/').replace('https://github.com/', base + '/').replace("Scheme -ne 'https'", "Scheme -ne 'http'")
            with open(path, 'w', encoding='utf-8-sig', newline='') as f:
                f.write(text)
        self.add_tool('build-runner', 'tools/Build-Runner')
        self.start_hub()
        before = self.get('/api/health')
        self.assertTrue(self.post('/api/tools/start', {'id': 'build-runner'})['ok'])
        checked = self.post('/api/tools/update/check', {'id': 'dev-toolbox', 'force': True})
        self.assertEqual((checked.get('update') or {}).get('version'), VERSION, checked)
        applied = self.post('/api/tools/update/apply', {'id': 'dev-toolbox', 'version': VERSION, 'restart': True})
        self.assertTrue(applied['ok'], applied)

        run_file = os.path.join(self.root, 'data', 'hub.json')

        def new_hub():
            try:
                with open(run_file, encoding='utf-8-sig') as f:
                    run = json.load(f)
                self.port = int(run['url'].rsplit(':', 1)[1])
                health = self.get('/api/health')
                return health if health['version'] == VERSION and self.hub.poll() is not None else None
            except (OSError, ValueError, KeyError):
                return None
        after = self.until(new_hub, 90)
        self.assertTrue(after, '新版 Hub 沒有接手')
        print(f"    {before['version']}（port {before['port']}）→ {after['version']}（port {after['port']}）", file=sys.stderr)
        store = os.path.join(self.inst, 'updates', 'dev-toolbox')
        with open(os.path.join(store, 'active.txt')) as f:
            self.assertEqual(f.read(), VERSION)
        self.assertEqual([x for x in os.listdir(store) if x.startswith('.stage') or x == 'previous.txt'], [])
        self.assertTrue(self.post('/api/shutdown')['ok'])
        self.assertTrue(self.until(lambda: not os.path.exists(run_file)))

        self.reader.join(5)
        self.hub.stdout.close()
        self.start_hub()   # 用原本的啟動檔再開一次，要載入新版
        self.assertEqual(self.get('/api/health')['version'], VERSION)
        self.assertTrue(self.post('/api/tools/start', {'id': 'build-runner'})['ok'])
        self.assertEqual(self.tool('build-runner')['running']['managed'], True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
