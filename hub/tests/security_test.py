"""Hub 的 HTTP 安全規則（spec/TOOL-SPEC.md 第 5 節）。用法：python security_test.py [PowerShell 執行檔]"""
import http.client
import subprocess
import unittest

from hub_fixture import HubTestCase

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

    def test_head_changes_nothing_and_lists_allowed_methods(self):
        self.assertTrue(self.post('/api/focus', {'tool': 'build-runner'})['ok'])
        c = http.client.HTTPConnection('127.0.0.1', self.port, timeout=30)
        self.addCleanup(c.close)
        c.request('HEAD', '/api/tools?page=1')
        r = c.getresponse()
        self.assertEqual((r.status, r.getheader('Allow'), r.read()), (405, 'GET, POST', b''))
        self.assertEqual(self.get('/api/tools?page=1')['focus'], 'build-runner')   # 焦點只給一次，HEAD 不能拿走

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
