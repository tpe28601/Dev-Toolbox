"""Hub 的 HTTP 安全規則（spec/TOOL-SPEC.md 第 5 節）。用法：python security_test.py [PowerShell 執行檔]

啟動複製到暫存資料夾的 Hub，不會碰到正在使用的 Hub、工具與資料。
"""
import http.client
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SHELL = sys.argv.pop(1) if len(sys.argv) > 1 and not sys.argv[1].startswith('-') else 'powershell.exe'
EVIL = {'Origin': 'http://evil.example'}


def free_port():
    with socket.socket() as s:
        s.bind(('127.0.0.1', 0))
        return s.getsockname()[1]


class HubSecurity(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix='hubtest-security-')
        self.addCleanup(shutil.rmtree, self.root, True)
        inst = os.path.join(self.root, 'inst')
        for name in ('hub', 'ui-kit'):
            shutil.copytree(os.path.join(REPO, name), os.path.join(inst, name))
        shutil.copy(os.path.join(REPO, 'tool.json'), inst)
        self.port = free_port()
        env = dict(os.environ, LOCALAPPDATA=os.path.join(self.root, 'lad'), DEVTOOLBOX_DATA=os.path.join(self.root, 'dt'))
        for path in (env['LOCALAPPDATA'], env['DEVTOOLBOX_DATA']):
            os.makedirs(path)
        self.hub = subprocess.Popen(
            [SHELL, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', os.path.join(inst, 'hub', 'Hub-Web.ps1'),
             '-Port', str(self.port), '-Force', '-InstallationRoot', inst, '-DataDir', os.path.join(self.root, 'data')],
            env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.addCleanup(self.hub.stdout.close)
        self.addCleanup(self.hub.wait)
        self.addCleanup(self.hub.kill)
        self.ready = self.hub.stdout.readline().decode('utf-8', 'replace').strip()
        threading.Thread(target=self.drain, daemon=True).start()
        self.assertEqual(self.ready, f'READY http://127.0.0.1:{self.port}')   # 舊版 Hub 更新時只讀第一行

    def drain(self):
        try:
            self.hub.stdout.read()
        except ValueError:
            pass   # 測試結束時已關閉

    def request(self, method, path, headers=None, body=None):
        c = http.client.HTTPConnection('127.0.0.1', self.port, timeout=15)
        try:
            c.request(method, path, body, headers or {})
            r = c.getresponse()
            return r.status, r.read()
        finally:
            c.close()

    def assert_running(self):
        with self.assertRaises(subprocess.TimeoutExpired):
            self.hub.wait(2)
        status, body = self.request('GET', '/api/health')
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body)['pid'], self.hub.pid)

    def test_head_cannot_shut_down_hub(self):
        status, _ = self.request('HEAD', '/api/shutdown', EVIL)
        self.assertEqual(status, 405)
        self.assert_running()

    def test_other_methods_cannot_shut_down_hub(self):
        for method in ('GET', 'PUT', 'DELETE', 'OPTIONS', 'PATCH'):
            with self.subTest(method):
                self.assertIn(self.request(method, '/api/shutdown', EVIL, '{}' if method in ('PUT', 'PATCH') else None)[0], (404, 405))
        self.assert_running()

    def test_post_needs_toolbox_header_and_own_origin(self):
        json_type = {'Content-Type': 'application/json'}
        for headers in (json_type, dict(json_type, **EVIL), dict(json_type, **EVIL, **{'X-Toolbox-Request': '1'})):
            with self.subTest(headers):
                self.assertEqual(self.request('POST', '/api/shutdown', headers, '{}')[0], 403)
        self.assert_running()

    def test_hub_page_can_shut_down_hub(self):
        headers = {'Content-Type': 'application/json', 'X-Toolbox-Request': '1', 'Origin': f'http://127.0.0.1:{self.port}'}
        self.assertEqual(self.request('POST', '/api/shutdown', headers, '{}')[0], 200)
        self.hub.wait(15)


if __name__ == '__main__':
    unittest.main(verbosity=2)
