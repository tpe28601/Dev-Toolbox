"""在 Hub 外啟動的工具沒有回應時，不能當成沒有在執行。用法：python unanswered_test.py [PowerShell 執行檔]"""
import http.server
import os
import socket
import subprocess
import sys
import threading
import unittest

from hub_fixture import HubTestCase


class UnansweredTool(HubTestCase):
    def start_outside_hub(self, directory):
        tool = subprocess.Popen([sys.executable, os.path.join(self.inst, *directory.split('/'), 'web.py')], stdout=subprocess.PIPE)
        self.addCleanup(tool.stdout.close)
        self.addCleanup(tool.wait)
        self.addCleanup(tool.kill)
        tool.stdout.readline()
        return tool

    def add_data(self):
        path = os.path.join(self.tool_data, 'build-runner')
        os.makedirs(path)
        return path

    def clear(self, path):
        return self.post('/api/tools/library', {'action': 'clearData', 'id': 'build-runner', 'confirm': True, 'path': path})

    def overview(self):
        tool = self.tool('build-runner')
        return tool['running'], tool['unanswered']

    def test_slow_tool_keeps_its_data_and_files(self):
        store = os.path.join(self.inst, 'updates', 'build-runner')
        self.add_tool('build-runner', 'updates/build-runner/0.2.0', '0.2.0', {'delay': {'/api/health': 1}})
        with open(os.path.join(store, 'active.txt'), 'w') as f:
            f.write('0.2.0')
        data = self.add_data()
        tool = self.start_outside_hub('updates/build-runner/0.2.0')
        self.start_hub()
        self.assertEqual(self.overview(), (None, True))
        self.assertEqual(self.clear(data)['error']['code'], 'TOOL_UNKNOWN')
        uninstall = self.post('/api/tools/library', {'action': 'uninstall', 'id': 'build-runner', 'confirm': True})
        self.assertEqual(uninstall['error']['code'], 'TOOL_UNKNOWN')
        self.assertTrue(os.path.isdir(data) and os.path.isdir(os.path.join(store, '0.2.0')))
        tool.kill()   # 每次操作都重新查，關閉後馬上可以清除
        tool.wait()
        self.assertEqual(self.overview(), (None, False))
        self.assertTrue(self.clear(data)['ok'])
        self.assertTrue(self.until(lambda: not os.path.exists(data)))

    def test_slow_tool_is_not_updated(self):
        store = os.path.join(self.inst, 'updates', 'build-runner')
        self.add_tool('build-runner', 'tools/Build-Runner', '0.1.0')
        self.add_tool('build-runner', 'updates/build-runner/0.2.0', '0.2.0', {'delay': {'/api/health': 1}})
        with open(os.path.join(store, 'active.txt'), 'w') as f:
            f.write('0.2.0')
        self.start_outside_hub('updates/build-runner/0.2.0')
        self.start_hub()
        self.assertTrue(self.post('/api/tools/update/pick', {'id': 'build-runner', 'version': '0.1.0'})['ok'])
        applied = self.post('/api/tools/update/apply', {'id': 'build-runner', 'version': '0.1.0', 'pick': True, 'restart': True})
        self.assertEqual(applied['error']['code'], 'TOOL_UNKNOWN')
        self.assertEqual(self.tool('build-runner')['version'], '0.2.0')

    def test_silent_port_keeps_data(self):
        port = self.add_tool('build-runner', 'tools/Build-Runner')
        data = self.add_data()
        with socket.socket() as silent:
            silent.bind(('127.0.0.1', port))
            silent.listen(5)
            self.start_hub()
            self.assertEqual(self.clear(data)['error']['code'], 'TOOL_UNKNOWN')
        self.assertTrue(os.path.isdir(data))

    def test_port_taken_just_after_the_overview_was_read(self):
        port = self.add_tool('build-runner', 'tools/Build-Runner')
        data = self.add_data()
        self.start_hub()
        self.assertEqual(self.overview(), (None, False))   # Hub 會記住監聽表半秒
        with socket.socket() as silent:
            silent.bind(('127.0.0.1', port))
            silent.listen(5)
            self.assertEqual(self.clear(data)['error']['code'], 'TOOL_UNKNOWN')
        self.assertTrue(os.path.isdir(data))

    def test_other_program_on_port_does_not_block(self):
        port = self.add_tool('build-runner', 'tools/Build-Runner')
        data = self.add_data()

        class NotFound(http.server.BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                self.send_error(404)
        other = http.server.ThreadingHTTPServer(('127.0.0.1', port), NotFound)
        self.addCleanup(other.server_close)
        self.addCleanup(other.shutdown)
        threading.Thread(target=other.serve_forever, daemon=True).start()
        self.start_hub()
        self.assertEqual(self.overview(), (None, False))
        self.assertTrue(self.clear(data)['ok'])
        self.assertTrue(self.until(lambda: not os.path.exists(data)))


if __name__ == '__main__':
    unittest.main(verbosity=2)
