"""安裝或更新到一半中斷後的復原。用法：python recovery_test.py [PowerShell 執行檔]"""
import os
import subprocess
import time
import unittest

from hub_fixture import SHELL, HubTestCase


class InterruptedUpdate(HubTestCase):
    def write(self, path, text):
        with open(path, 'w', newline='') as f:   # Hub 寫的檔案固定用 LF
            f.write(text)

    def test_install_steps(self):
        script = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'interrupted-update.ps1')
        r = subprocess.run([SHELL, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command',
                            f"[Console]::OutputEncoding = [Text.Encoding]::UTF8; & '{script}' -Root '{self.root}'; exit $LASTEXITCODE"],
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        output = r.stdout.decode('utf-8', 'replace')
        print(output)
        self.assertEqual((r.returncode, 'FAIL' in output, output.count("PASS")), (0, False, 34), output)

    def test_hub_goes_back_to_previous_version_on_start(self):
        store = os.path.join(self.inst, 'updates', 'build-runner')
        for version in ('0.1.0', '0.2.0'):
            self.add_tool('build-runner', f'updates/build-runner/{version}', version)
        self.write(os.path.join(store, 'active.txt'), '0.2.0')
        self.write(os.path.join(store, 'previous.txt'), '0.1.0\n0.2.0\n\n0.1.0\n')
        os.makedirs(os.path.join(store, '.stage-0123abcd', 'payload'))
        os.makedirs(os.path.join(store, '.mine'))
        self.start_hub()
        tool = self.tool('build-runner')
        self.assertEqual((tool['version'], tool['installed']), ('0.1.0', True))
        self.until(lambda: not os.path.exists(os.path.join(store, '.stage-0123abcd')))
        self.assertEqual(sorted(os.listdir(store)), ['.mine', '0.1.0', '0.2.0', 'active.txt', 'update.lock'])
        self.stop_hub_and_read()
        self.assertIn('0.1.0', self.text)

    def test_tool_with_broken_pointer_stays_installed(self):
        store = os.path.join(self.inst, 'updates', 'build-runner')
        self.add_tool('build-runner', 'updates/build-runner/0.2.0', '0.2.0')
        self.write(os.path.join(store, 'active.txt'), '')
        self.start_hub()
        self.assertEqual(self.tool('build-runner')['version'], '0.2.0')

    def test_unknown_backup_is_kept_and_reported(self):
        store = os.path.join(self.inst, 'updates', 'build-runner')
        self.add_tool('build-runner', 'updates/build-runner/0.2.0', '0.2.0')
        self.write(os.path.join(store, 'active.txt'), '0.2.0')
        stale = os.path.join(store, '.stage-0123abcd', 'stale')
        os.makedirs(stale)
        self.write(os.path.join(stale, 'web.py'), 'only copy')
        self.start_hub()
        self.assertEqual(self.tool('build-runner')['version'], '0.2.0')
        self.stop_hub_and_read()
        self.assertTrue(os.path.exists(os.path.join(stale, 'web.py')))
        self.assertIn('.stage-0123abcd', self.text)

    def test_unfinished_removal_is_cleaned_up(self):
        trash = [os.path.join(base, '.removed-' + '0' * 32) for base in (os.path.join(self.inst, 'updates'), self.tool_data)]
        for path in trash:
            os.makedirs(os.path.join(path, 'x'))
        self.start_hub()
        self.assertTrue(self.until(lambda: not any(map(os.path.exists, trash))))

    def test_old_download_is_cleaned_up(self):
        temp = os.path.join(self.root, 'tmp')
        os.makedirs(temp)
        self.env.update(TEMP=temp, TMP=temp, TMPDIR=temp)
        old, new, other = (os.path.join(temp, x) for x in ('dev-toolbox-dl-' + '0' * 32 + '.zip', 'dev-toolbox-dl-' + '1' * 32 + '.zip', 'mine.zip'))
        for path in (old, new, other):
            self.write(path, 'x')
        for path in (old, other):
            os.utime(path, (time.time() - 7200,) * 2)
        self.start_hub()
        self.assertTrue(self.until(lambda: not os.path.exists(old)))
        self.assertTrue(os.path.exists(new) and os.path.exists(other))   # 新的可能是另一個 Hub 正在下載

    def stop_hub_and_read(self):
        self.post('/api/shutdown')
        self.hub.wait(20)
        self.reader.join(5)
        self.text = b''.join(self.output).decode('utf-8', 'replace')


if __name__ == '__main__':
    unittest.main(verbosity=2)
