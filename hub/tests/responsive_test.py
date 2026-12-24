"""等工具、Python 或刪除檔案時，Hub 要能照常回應其他請求。用法：python responsive_test.py [PowerShell 執行檔]"""
import contextlib
import os
import socket
import subprocess
import sys
import threading
import time
import unittest

from hub_fixture import HubTestCase

WINDOWS = os.name == 'nt'
LIMIT = .35   # 秒；每一種等待都至少 1.4 秒（沒有回應的 port 除外，它等 0.4 秒）


class HubStaysResponsive(HubTestCase):
    @contextlib.contextmanager
    def responsive(self):
        """區塊執行期間一直讀 /api/health，最久的一次要在 LIMIT 內。"""
        slowest = [0]
        stop = threading.Event()

        def watch():
            while not stop.is_set():
                started = time.time()
                self.get('/api/health')
                slowest[0] = max(slowest[0], time.time() - started)
                time.sleep(.02)
        self.get('/api/health')
        thread = threading.Thread(target=watch)
        thread.start()
        try:
            yield
        finally:
            stop.set()
            thread.join()
        print(f'    最久 {slowest[0] * 1000:.0f} ms', file=sys.stderr)
        self.assertLess(slowest[0], LIMIT)

    def slow_python(self, seconds, version):
        """假的 python：等幾秒才印出版本。"""
        path = os.path.join(self.root, 'python.cmd' if WINDOWS else 'python')
        with open(path, 'w') as f:
            f.write(f'@ping -n {seconds + 1} 127.0.0.1 >nul\n@echo {version}\n' if WINDOWS else f'#!/bin/sh\nsleep {seconds}\necho {version}\n')
        os.chmod(path, 0o755)
        return path

    def test_silent_program_on_tool_port(self):
        port = self.add_tool('build-runner', 'tools/Build-Runner')
        with socket.socket() as silent:
            silent.bind(('127.0.0.1', port))
            silent.listen(50)
            self.start_hub()
            with self.responsive():
                for _ in range(4):
                    self.assertIsNone(self.tool('build-runner')['running'])
                    self.assertTrue(self.post('/api/tools/jobs/refresh')['ok'])

    def test_tool_started_outside_hub_is_found(self):
        port = self.add_tool('build-runner', 'tools/Build-Runner')
        tool = subprocess.Popen([sys.executable, os.path.join(self.inst, 'tools', 'Build-Runner', 'web.py')], stdout=subprocess.PIPE)
        self.addCleanup(tool.stdout.close)
        self.addCleanup(tool.wait)
        self.addCleanup(tool.kill)
        tool.stdout.readline()
        self.start_hub()
        running = self.tool('build-runner')['running']
        self.assertEqual((running['port'], running['pid'], running['managed']), (port, tool.pid, False))
        self.assertTrue(self.post('/api/tools/stop', {'id': 'build-runner'})['ok'])
        self.assertIsNone(self.tool('build-runner')['running'])

    def test_tool_slow_to_stop(self):
        self.add_tool('build-runner', 'tools/Build-Runner', config={'delay': {'/api/shutdown': 3}})
        self.start_hub()
        self.assertTrue(self.post('/api/tools/start', {'id': 'build-runner'})['ok'])
        with self.responsive():
            stopped = self.post('/api/tools/stop', {'id': 'build-runner'})
        self.assertTrue(stopped['result']['clean'], stopped)   # 自己關閉，沒有被強制結束
        self.assertIsNone(self.tool('build-runner')['running'])

    def test_embed_check(self):
        self.add_tool('build-runner', 'tools/Build-Runner', config={'delay': {'/': 1.4}, 'headers': {'X-Frame-Options': 'DENY'}})
        self.add_tool('code-flow', 'tools/Code-Flow', config={'headers': {'Content-Security-Policy': "frame-ancestors 'self' http://127.0.0.1:1"}})
        self.add_tool('kvm-scope', 'tools/KVM-Scope', config={'delay': {'/': 5}})
        self.start_hub()
        for tool_id in ('build-runner', 'code-flow', 'kvm-scope'):
            self.assertTrue(self.post('/api/tools/start', {'id': tool_id})['ok'])
        with self.responsive():
            self.assertIn('X-Frame-Options', self.post('/api/tools/embed-check', {'id': 'build-runner'})['reason'])
            self.assertIn('http://127.0.0.1:1', self.post('/api/tools/embed-check', {'id': 'code-flow'})['reason'])
            self.assertTrue(self.post('/api/tools/embed-check', {'id': 'kvm-scope'})['embeddable'])   # 讀不到就不阻擋

    def test_slow_python_version(self):
        self.add_tool('build-runner', 'tools/Build-Runner')
        python = self.env['DEVTOOLBOX_PYTHON'] = self.slow_python(2, '3.12.1')
        self.start_hub()
        with self.responsive():
            self.assertEqual(self.tool('build-runner')['runtimeDetail'], 'Python（環境變數）')
            detail = self.until(lambda: '3.12.1' in self.tool('build-runner')['runtimeDetail'])
            self.assertTrue(detail)
            source = next(s for s in self.get('/api/python')['sources'] if s['source'] == 'env')
            self.assertEqual((source['version'], source['usable']), ('3.12.1', True))
            self.assertEqual(self.post('/api/python/check', {'path': python})['result']['version'], '3.12.1')
            saved = self.post('/api/settings', {'pythonPath': python, 'notify': False})['settings']
            self.assertEqual((saved['pythonPath'], saved['notify']), (python, False))

    def test_python_that_cannot_be_used(self):
        self.start_hub()
        old = self.slow_python(1, '3.8.1')
        self.assertEqual(self.post('/api/settings', {'pythonPath': old, 'notify': False})['error']['code'], 'BAD_PYTHON')
        settings = self.get('/api/settings')['settings']
        self.assertEqual((settings['pythonPath'] or '', settings['notify']), ('', True))
        never = self.slow_python(20, '3.12.1')
        with self.responsive():
            self.assertEqual(self.post('/api/python/check', {'path': never})['result']['message'], '執行逾時')

    def test_lite_tool_python_check(self):
        self.add_tool('build-runner', 'updates/build-runner/0.2.0', '0.2.0')
        store = os.path.join(self.inst, 'updates', 'build-runner')
        with open(os.path.join(store, 'active.txt'), 'w') as f:
            f.write('0.2.0')
        saved = os.path.join(store, '0.2.0', '.hub-python')
        with open(saved, 'w') as f:
            f.write(self.slow_python(2, 'x'))
        self.start_hub()
        with self.responsive():
            answers = []
            first = threading.Thread(target=lambda: answers.append(self.post('/api/tools/start', {'id': 'build-runner'})))
            first.start()
            time.sleep(.6)
            second = self.post('/api/tools/start', {'id': 'build-runner'})
            self.assertEqual(second['error']['code'], 'ALREADY_STARTING', second)
            first.join()
        self.assertEqual(answers[0]['error']['code'], 'ENV_MISSING')
        if WINDOWS:   # 檢查的結果要是 Windows 路徑才算數
            with open(saved, 'w') as f:
                f.write(sys.executable)
            self.assertTrue(self.post('/api/tools/start', {'id': 'build-runner'})['ok'])

    def test_removing_large_folders(self):
        self.add_tool('build-runner', 'updates/build-runner/0.2.0', '0.2.0')
        store = os.path.join(self.inst, 'updates', 'build-runner')
        with open(os.path.join(store, 'active.txt'), 'w') as f:
            f.write('0.2.0')
        data = os.path.join(self.tool_data, 'build-runner')
        for base in (store, data):
            for i in range(60):
                folder = os.path.join(base, 'many', str(i))
                os.makedirs(folder)
                for k in range(100):
                    open(os.path.join(folder, str(k)), 'w').close()
        self.start_hub()
        with self.responsive():
            answers = []
            clear = threading.Thread(target=lambda: answers.append(self.post('/api/tools/library', {'action': 'clearData', 'id': 'build-runner', 'confirm': True, 'path': data})))
            clear.start()
            time.sleep(.1)
            start = self.post('/api/tools/start', {'id': 'build-runner'})
            clear.join()
            self.assertTrue(answers[0]['ok'], answers)
            self.assertEqual(start['error']['code'], 'TOOL_BUSY', start)   # 清除期間不能啟動
            self.assertFalse(os.path.exists(data))
            self.assertTrue(self.post('/api/tools/library', {'action': 'visibility', 'id': 'build-runner', 'hidden': True})['ok'])
            removed = self.post('/api/tools/library', {'action': 'uninstall', 'id': 'build-runner', 'confirm': True})
            self.assertTrue(removed['ok'], removed)
        tool = self.tool('build-runner')
        self.assertEqual((tool['installed'], tool['hidden']), (False, False))
        self.assertFalse(os.path.exists(store))
        self.assertEqual([x for d in (self.tool_data, os.path.dirname(store)) for x in os.listdir(d) if x.startswith('.removed')], [])


if __name__ == '__main__':
    unittest.main(verbosity=2)
