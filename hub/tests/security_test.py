"""Hub 的 HTTP 安全規則（spec/TOOL-SPEC.md 第 5 節）。用法：python security_test.py [PowerShell 執行檔]"""
import http.client
import os
import re
import subprocess
import unittest

from hub_fixture import REPO, HubTestCase

EVIL = {'Origin': 'http://evil.example'}


class HubSecurity(HubTestCase):
    def setUp(self):
        super().setUp()
        self.start_hub()

    def assert_running(self):
        with self.assertRaises(subprocess.TimeoutExpired):
            self.hub.wait(2)
        self.assertEqual(self.get('/api/health')['pid'], self.hub.pid)

    def test_head_cannot_shut_down_hub(self):
        self.assertEqual(self.request('HEAD', '/api/shutdown', EVIL)[0], 405)
        self.assert_running()

    def allow(self, method, path):
        c = http.client.HTTPConnection('127.0.0.1', self.port, timeout=30)
        try:
            c.request(method, path)
            r = c.getresponse()
            r.read()
            return r.status, r.getheader('Allow')
        finally:
            c.close()

    def test_head_changes_nothing(self):
        self.assertTrue(self.post('/api/focus', {'tool': 'build-runner'})['ok'])
        self.assertEqual(self.allow('HEAD', '/api/tools?page=1'), (405, 'GET'))
        self.assertEqual(self.get('/api/tools?page=1')['focus'], 'build-runner')   # 焦點只給一次，HEAD 不能拿走

    def test_every_route_lists_its_methods(self):
        """路徑直接從 Route-Request 讀出來，新增路徑卻忘了登記時會失敗。"""
        with open(os.path.join(REPO, 'hub', 'Hub-Web.ps1'), encoding='utf-8-sig') as f:
            source = f.read()
        source = source[source.index('function Route-Request'):source.index('function Handle-Client')]
        parts = source.split('    # POST\n')
        self.assertEqual(len(parts), 2)
        get = set(re.findall(r"^            '(/api/[^']+)' \{", parts[0], re.M))
        cases = re.findall(r"^        (?:\{ \$_ -in )?('/api/.+?)\s*\} \{|^        '(/api/[^']+)' \{", parts[1], re.M)
        post = {path for many, one in cases for path in (re.findall(r"/api/[^']+", many) if many else [one])}
        self.assertIn('/api/cleanup/execute', post)
        self.assertGreater(len(get), 8)
        self.assertGreater(len(post), 18)
        for path in sorted(get | post):
            allowed = ', '.join(m for m, paths in (('GET', get), ('POST', post)) if path in paths)
            with self.subTest(path):
                self.assertEqual(self.allow('HEAD', path), (405, allowed))
                if path not in get:
                    self.assertEqual(self.allow('GET', path), (405, 'POST'))
        self.assertEqual(self.allow('HEAD', '/'), (405, 'GET'))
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
        self.assertTrue(self.post('/api/shutdown')['ok'])
        self.hub.wait(15)


if __name__ == '__main__':
    unittest.main(verbosity=2)
