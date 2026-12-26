"""安裝或更新到一半中斷後的復原。用法：python recovery_test.py [PowerShell 執行檔]"""
import json
import os
import shutil
import subprocess
import time
import unittest

from hub_fixture import REPO, SHELL, HubTestCase, free_port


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
        self.assertEqual((r.returncode, 'FAIL' in output, output.count("PASS")), (0, False, 37), output)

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
        trash = [os.path.join(base, '.removed-' + '0' * 32) for base in (
            os.path.join(self.inst, 'updates'), os.path.join(self.inst, 'updates', 'build-runner'), self.tool_data)]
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


class InterruptedHubUpdate(HubTestCase):
    """Hub 自己更新到一半中斷：重開時要直接用原本的版本，新版壞掉也一樣。"""
    SERVE = '-OpenBrowser -InstallationRoot $InstallationRoot'

    def setUp(self):
        super().setUp()
        with open(os.path.join(REPO, 'tool.json'), encoding='utf-8') as f:
            self.old = json.load(f)
        path = os.path.join(self.inst, 'hub', 'hub.ps1')   # serve 會開瀏覽器，也不能指定 port 和資料夾
        with open(path, encoding='utf-8-sig', newline='') as f:
            text = f.read()
        self.assertEqual(text.count(self.SERVE), 1)
        with open(path, 'w', encoding='utf-8-sig', newline='') as f:
            f.write(text.replace(self.SERVE, '-Port $env:HUBTEST_PORT -Force -InstallationRoot $InstallationRoot -DataDir $env:HUBTEST_DATA'))
        self.store = os.path.join(self.inst, 'updates', 'dev-toolbox')

    def add_hub(self, version, broken=None):
        path = os.path.join(self.store, version)
        for name in ('hub', 'ui-kit'):
            shutil.copytree(os.path.join(self.inst, name), os.path.join(path, name))
        with open(os.path.join(path, 'tool.json'), 'w', encoding='utf-8') as f:
            json.dump(dict(self.old, version=version), f)
        if broken:
            with open(os.path.join(path, 'hub', broken), 'w') as f:
                f.write('if ( {{{')
        return path

    def interrupt(self, before=''):
        for name, text in (('active.txt', '9.9.9'), ('previous.txt', f'{before}\n9.9.9\n\n{before or self.old["version"]}\n')):
            with open(os.path.join(self.store, name), 'w', newline='') as f:
                f.write(text)

    def reopen(self, root, script='hub.ps1'):
        """開 Hub，回傳實際執行的版本。"""
        self.port = free_port()
        data = os.path.join(self.root, 'data')
        args = ['serve'] if script == 'hub.ps1' else ['-Port', str(self.port), '-Force', '-DataDir', data]
        if root != self.inst or script != 'hub.ps1':
            args += ['-InstallationRoot', self.inst]
        with open(os.path.join(self.root, 'hub.log'), 'wb') as log:
            hub = subprocess.Popen([SHELL, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', os.path.join(root, 'hub', script), *args],
                                   env=dict(self.env, HUBTEST_PORT=str(self.port), HUBTEST_DATA=data), stdout=log, stderr=log)
        try:
            def version():
                if hub.poll() is not None:
                    return 'exited'
                try:
                    return self.get('/api/health')['version']
                except OSError:
                    return None
            found = self.until(version, 60)
            if found != 'exited':
                self.post('/api/shutdown')
                hub.wait(20)
        finally:
            if hub.poll() is None:
                hub.kill()
                hub.wait()
        if found == 'exited':
            with open(os.path.join(self.root, 'hub.log'), encoding='utf-8', errors='replace') as f:
                print(f.read()[-2000:])
        return found

    def test_goes_back_at_once(self):
        self.add_hub('9.9.9')
        self.interrupt()
        self.assertEqual(self.reopen(self.inst), self.old['version'])
        self.assertFalse(os.path.exists(os.path.join(self.store, 'previous.txt')))

    def test_goes_back_when_the_new_version_cannot_start(self):
        for broken in ('hub.ps1', 'Hub-Web.ps1'):
            with self.subTest(broken):
                shutil.rmtree(self.store, True)
                self.add_hub('9.9.9', broken)
                self.interrupt()
                self.assertEqual(self.reopen(self.inst), self.old['version'])

    def test_goes_back_to_an_updated_version(self):
        self.add_hub('9.9.8')
        self.add_hub('9.9.9', 'hub.ps1')
        self.interrupt('9.9.8')
        self.assertEqual(self.reopen(self.inst), '9.9.8')

    def test_started_by_an_older_launcher(self):
        """安裝資料夾的啟動檔不會跟著更新，舊的會直接執行新版：由新版自己改回去。"""
        for script in ('hub.ps1', 'Hub-Web.ps1'):
            for before in ('', '9.9.8'):
                with self.subTest(script=script, before=before):
                    shutil.rmtree(self.store, True)
                    if before:
                        self.add_hub(before)
                    new = self.add_hub('9.9.9')
                    self.interrupt(before)
                    self.assertEqual(self.reopen(new, script), before or self.old['version'])

    def test_finished_update_stays(self):
        new = self.add_hub('9.9.9')
        self.interrupt()
        os.remove(os.path.join(self.store, 'previous.txt'))
        self.assertEqual(self.reopen(self.inst), '9.9.9')
        self.assertEqual(self.reopen(new), '9.9.9')


if __name__ == '__main__':
    unittest.main(verbosity=2)
