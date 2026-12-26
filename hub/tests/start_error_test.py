"""啟動失敗的原因會留著，直到再次啟動。用法：python start_error_test.py [PowerShell 執行檔]"""
import json
import os
import subprocess
import sys
import unittest

from hub_fixture import HubTestCase


class StartError(HubTestCase):
    def tool_file(self, name):
        return os.path.join(self.inst, 'tools', 'Build-Runner', name)

    def start(self):
        return self.post('/api/tools/start', {'id': 'build-runner'})

    def test_reason_stays_until_the_tool_starts(self):
        self.add_tool('build-runner', 'tools/Build-Runner')
        with open(self.tool_file('web.py')) as f:
            good = f.read()
        with open(self.tool_file('web.py'), 'w') as f:
            f.write('import no_such_module_for_test')
        self.start_hub()
        self.assertIsNone(self.tool('build-runner')['startError'])

        failed = self.start()
        self.assertEqual(failed['error']['code'], 'START_FAILED')
        error = self.tool('build-runner')['startError']
        self.assertEqual(error['message'], failed['error']['message'])
        self.assertIn('no_such_module_for_test', error['message'])
        self.assertTrue(error['log'])
        self.assertGreater(error['time'], 0)
        self.assertIn('no_such_module_for_test', self.get('/api/tools/log?id=build-runner')['errors'])

        with open(self.tool_file('web.py'), 'w') as f:
            f.write(good)
        self.assertTrue(self.start()['ok'])
        self.assertIsNone(self.tool('build-runner')['startError'])
        self.assertEqual(self.start()['error']['code'], 'ALREADY_RUNNING')   # 已在執行不算啟動失敗
        self.assertTrue(self.post('/api/tools/stop', {'id': 'build-runner'})['ok'])
        self.assertIsNone(self.tool('build-runner')['startError'])

    def test_long_output_is_cut_and_keeps_chinese(self):
        self.add_tool('build-runner', 'tools/Build-Runner')
        with open(self.tool_file('web.py'), 'w', encoding='utf-8') as f:
            f.write("import sys\nsys.stderr.buffer.write(('x' * 100000 + '\\nValueError: 找不到設定檔\\n').encode('utf-8'))\nsys.exit(1)\n")
        self.start_hub()
        self.start()
        message = self.tool('build-runner')['startError']['message']
        self.assertTrue(message.endswith('ValueError: 找不到設定檔'), message[-100:])
        self.assertLess(len(message), 400)
        self.assertGreater(len(self.get('/api/tools/log?id=build-runner')['errors']), 100000)

    def test_reason_is_gone_after_the_tool_ran_outside_the_hub(self):
        self.add_tool('build-runner', 'tools/Build-Runner')
        with open(self.tool_file('web.py')) as f:
            good = f.read()
        with open(self.tool_file('web.py'), 'w') as f:
            f.write('import no_such_module_for_test')
        self.start_hub()
        self.start()
        self.assertTrue(self.tool('build-runner')['startError'])
        with open(self.tool_file('web.py'), 'w') as f:
            f.write(good)
        with subprocess.Popen([sys.executable, self.tool_file('web.py')], stdout=subprocess.PIPE) as tool:
            try:
                tool.stdout.readline()
                self.assertTrue(self.until(lambda: self.tool('build-runner')['running']))
            finally:
                tool.kill()
        self.assertTrue(self.until(lambda: not self.tool('build-runner')['running']))
        self.assertIsNone(self.tool('build-runner')['startError'])

    def test_program_that_cannot_be_opened(self):
        self.add_tool('build-runner', 'tools/Build-Runner', runtime='exe')
        with open(self.tool_file('tool.json')) as f:
            manifest = json.load(f)
        manifest['web']['entry'] = 'web.exe'
        with open(self.tool_file('tool.json'), 'w') as f:
            json.dump(manifest, f)
        with open(self.tool_file('web.exe'), 'w') as f:
            f.write('not a program')
        self.start_hub()
        failed = self.start()
        error = self.tool('build-runner')['startError']
        self.assertEqual(error['message'], failed['error']['message'])
        self.assertFalse(error['log'])

    def test_missing_entry_has_no_log(self):
        self.add_tool('build-runner', 'tools/Build-Runner')
        with open(self.tool_file('tool.json')) as f:
            manifest = json.load(f)
        manifest['web']['entry'] = 'missing.py'
        with open(self.tool_file('tool.json'), 'w') as f:
            json.dump(manifest, f)
        self.start_hub()
        self.assertEqual(self.start()['error']['code'], 'ENV_MISSING')
        error = self.tool('build-runner')['startError']
        self.assertIn('missing.py', error['message'])
        self.assertFalse(error['log'])


if __name__ == '__main__':
    unittest.main()
