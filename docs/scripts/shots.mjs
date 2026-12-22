// 一鍵重拍文件截圖：npm run shots（全部）或 npm run shots -- code-flow hub（指定工具）
// 做法：把主 repo 與子模組「已 commit 的檔案」攤平到假資料夾，用假 repo、假金鑰、假設定啟動每個工具，
// 再用本機的 Edge 或 Chrome 拍照。不讀你自己的設定、金鑰和工具資料，也不碰正在執行的服務。
//   --stage <資料夾>  假資料放哪裡（會出現在畫面上，預設 C:\dt-demo，結束後刪除）
//   --keep            保留假資料夾，方便查問題
// KVM Scope 只用模擬的鍵盤滑鼠和模擬的 SUT 畫面，不開擷取卡；需要實機的畫面列在 docs/shots-todo.md。
import { execFileSync, spawn } from 'node:child_process'
import { cpSync, existsSync, mkdirSync, readdirSync, renameSync, rmSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { chromium } from 'playwright-core'
import { recompress } from './png.mjs'
import { docsDir, rootDir, submodules } from './repos.mjs'

const args = process.argv.slice(2)
const option = (name, fallback) => (args.includes(name) ? args[args.indexOf(name) + 1] : fallback)
const stage = option('--stage', 'C:\\dt-demo')
const wanted = args.filter((a, i) => !a.startsWith('--') && args[i - 1] !== '--stage')
const shotsDir = join(docsDir, 'public', 'shots')
const maxBytes = 300 * 1024
const marker = join(stage, '.dev-toolbox-shots')
const app = join(stage, 'app')
const src = join(stage, 'src')
const home = join(stage, 'home')
const gitUsrBin = 'C:\\Program Files\\Git\\usr\\bin'

// ---------------- 隔離的環境 ----------------
// Git 內附的 gpg 只認 /c/… 這種路徑
const posix = (path) => path.replace(/^([A-Za-z]):/, (_, drive) => `/${drive.toLowerCase()}`).replaceAll('\\', '/')
const env = Object.fromEntries(Object.entries(process.env).filter(([key]) =>
  !/^(BIOS_AUTOMATION|KVM_SCOPE|DEVTOOLBOX|SSH_|GIT_|GNUPG|GPG_|PYTHONHOME|PYTHONPATH|NoDefaultCurrentDirectory|OneDrive)/i.test(key)))
Object.assign(env, {
  DEVTOOLBOX_DATA: join(stage, 'data'), BIOS_AUTOMATION_DATA: join(stage, 'data', 'kvm-scope'),
  HOME: home, USERPROFILE: home, LOCALAPPDATA: join(home, 'AppData', 'Local'), APPDATA: join(home, 'AppData', 'Roaming'),
  GNUPGHOME: posix(join(home, '.gnupg')), GIT_CONFIG_GLOBAL: join(home, '.gitconfig'), PYTHONDONTWRITEBYTECODE: '1'
})
const run = (file, argv, opts = {}) => execFileSync(file, argv, { env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], ...opts })
const git = (cwd, ...argv) => run('git', ['-C', cwd, ...argv])
const write = (path, text) => { mkdirSync(dirname(path), { recursive: true }); writeFileSync(path, text) }
const json = (path, value) => write(path, JSON.stringify(value, null, 2))

function prepareStage() {
  if (existsSync(stage)) {
    if (!existsSync(marker)) throw new Error(`${stage} 已存在，而且不是這支腳本建立的。請用 --stage 換一個資料夾。`)
    removeStage()
  }
  for (const dir of [app, src, env.LOCALAPPDATA, env.APPDATA, env.DEVTOOLBOX_DATA]) mkdirSync(dir, { recursive: true })
  writeFileSync(marker, '')
  // 只攤平已 commit 的檔案，未登錄的本機工具和未 commit 的修改不會進到畫面
  const extract = (repo, target) => {
    mkdirSync(target, { recursive: true })
    const tar = join(stage, 'tree.tar')
    execFileSync('git', ['-C', repo, 'archive', '--format=tar', '-o', tar, 'HEAD'])
    execFileSync('C:\\Windows\\System32\\tar.exe', ['-xf', tar, '-C', target])
    rmSync(tar)
  }
  extract(rootDir, app)
  for (const sub of submodules()) extract(sub.dir, join(app, sub.path))
  write(env.GIT_CONFIG_GLOBAL, '[user]\n\tname = Demo User\n\temail = demo@example.com\n[init]\n\tdefaultBranch = main\n[core]\n\tautocrlf = false\n')
}
const removeStage = () => rmSync(stage, { recursive: true, force: true, maxRetries: 10, retryDelay: 300 })

// ---------------- 啟動與關閉工具 ----------------
const running = []
function start(file, argv, cwd) {
  const child = spawn(file, argv, { cwd, env, stdio: ['ignore', 'pipe', 'pipe'], windowsHide: true })
  running.push(child)
  return new Promise((resolve, reject) => {
    let out = ''
    const timer = setTimeout(() => reject(new Error(`啟動逾時：${argv.join(' ')}\n${out}`)), 60000)
    const read = (chunk) => {
      out += chunk
      const ready = out.match(/READY (http:\/\/127\.0\.0\.1:\d+)/)
      if (ready) { clearTimeout(timer); resolve(ready[1]) }
    }
    child.stdout.on('data', read)
    child.stderr.on('data', read)
    child.on('exit', (code) => { clearTimeout(timer); reject(new Error(`${argv.join(' ')} 結束（${code}）\n${out}`)) })
  })
}
const python = (entry, port, ...more) => start('python', [entry, '--port', String(port), ...more], dirname(entry))
const powershell = (entry, port, ...more) =>
  start('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', entry, '-Port', String(port), ...more], dirname(entry))
const tool = (name, entry) => join(app, 'tools', name, entry)
function stopAll() {
  for (const child of running.splice(0)) {
    if (child.exitCode === null) { try { execFileSync('taskkill', ['/PID', String(child.pid), '/T', '/F'], { stdio: 'ignore' }) } catch { /* 已經結束 */ } }
  }
  try { run(join(gitUsrBin, 'gpgconf.exe'), ['--kill', 'all']) } catch { /* 沒有啟動過 */ }
}
async function post(url, path, body, method = 'POST') {
  const response = await fetch(url + path, { method, headers: { 'Content-Type': 'application/json', 'X-Toolbox-Request': '1' }, body: JSON.stringify(body) })
  const text = await response.text()
  if (!response.ok) throw new Error(`${path} → ${response.status} ${text}`)
  const value = text ? JSON.parse(text) : {}
  return value.result ?? value
}

// ---------------- 拍照 ----------------
let browser
async function open(url, hash = '') {
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, colorScheme: 'light', locale: 'zh-TW', timezoneId: 'Asia/Taipei', reducedMotion: 'reduce' })
  const page = await context.newPage()
  page.setDefaultTimeout(20000)
  page.on('response', (res) => { if (res.status() >= 400) res.text().then((text) => console.log(`  ! ${res.status()} ${res.url()} ${text.slice(0, 200)}`), () => {}) })
  await page.goto(`${url}/?theme=light&style=lite${hash}`)
  await page.waitForLoadState('load')
  return page
}
async function shot(page, file) {
  const path = join(shotsDir, file)
  mkdirSync(dirname(path), { recursive: true })
  await page.mouse.move(0, 0)
  await page.evaluate(() => document.fonts.ready)
  // 等右下角的提示收起、淡入動畫結束
  await page.waitForFunction(() => ![...document.querySelectorAll('.tb-toast, #toast')].some((el) => el.offsetParent !== null && el.textContent.trim()), undefined, { timeout: 15000 }).catch(() => {})
  await page.waitForTimeout(400)
  const image = recompress(await page.screenshot({ animations: 'disabled', caret: 'hide' }), maxBytes)
  writeFileSync(path, image)
  const size = image.length
  console.log(`${size > maxBytes ? '✗ 超過 300 KB' : '✓'} ${file} ${Math.round(size / 1024)} KB`)
  if (size > maxBytes) process.exitCode = 1
}
const fill = async (page, selector, value) => { await page.fill(selector, value); await page.dispatchEvent(selector, 'change') }

// ---------------- 假資料 ----------------
function sampleRepo(dir, files) {
  for (const [name, text] of Object.entries(files)) write(join(dir, name), text)
  git(stage, 'init', '-q', dir)
  git(dir, 'add', '.')
  git(dir, 'commit', '-q', '-m', 'Add sample platform')
}
const commit = (dir, name, message) => { write(join(dir, name), `${message}\n`); git(dir, 'add', '.'); git(dir, 'commit', '-q', '-m', message) }

const recipes = {
  async hub() {
    const url = await powershell(join(app, 'hub', 'Hub-Web.ps1'), 18700, '-Force', '-DataDir', join(stage, 'data', 'dev-toolbox-hub'))
    for (const id of ['build-runner', 'code-flow']) await post(url, '/api/tools/start', { id })
    const page = await open(url)
    await page.waitForFunction(() => document.querySelectorAll('#dashGrid > *').length >= 8 && document.querySelector('#dashMetrics').innerText.includes('2 / 8'))
    await shot(page, 'hub/overview-1.png')
    await page.click('#navManage')
    await page.waitForFunction(() => document.querySelector('#libraryList').children.length > 0)
    await shot(page, 'hub/manage-1.png')
    await page.click('#navSettings')
    await page.waitForSelector('#lookCards')
    await shot(page, 'hub/settings-1.png')
    for (const id of ['build-runner', 'code-flow']) await post(url, '/api/tools/stop', { id })
  },

  async 'build-runner'() {
    const bat = (body) => ['@echo off', ...body, ''].join('\r\n')
    const build = bat(['echo Building OemPkg/SamplePlatform.dsc', 'echo Build environment: Windows',
      ...['PlatformPei', 'CpuDxe', 'TimerDxe', 'SetupDxe', 'SampleIoDxe'].map((m) => `echo Building ... OemPkg/${m}/${m}.inf [X64]`),
      'if "%~1"=="-slow" ping -n 60 127.0.0.1 >nul', 'if not exist Build mkdir Build', '>Build\\SamplePlatform.bin echo sample',
      'echo Generating SamplePlatform.fd', 'echo - Done -', 'exit /b 0'])
    const broken = bat(['echo Building ... OemPkg/SetupDxe/SetupDxe.inf [X64]',
      'echo OemPkg\\SetupDxe\\Setup.c(128): error C2065: \'mSampleOption\': undeclared identifier',
      'echo NMAKE : fatal error U1077: \'cl.exe\' : return code \'0x2\'', 'echo - Failed -', 'exit /b 1'])
    const repos = { 'SamplePlatform-A': build, 'SamplePlatform-B': build, 'SamplePlatform-C': broken }
    for (const [name, text] of Object.entries(repos)) {
      sampleRepo(join(src, name), { 'build.bat': text, 'clean.bat': bat(['echo Cleaning Build folder', 'exit /b 0']), '.gitignore': 'Build/\n' })
    }
    const url = await python(tool('Build-Runner', 'build_runner/web.py'), 18740)
    const ws = {}
    for (const name of Object.keys(repos)) ws[name] = (await post(url, '/api/workspaces', { name, path: join(src, name) })).id
    const step = (name, ...argv) => ({ name, argv, cwd: '.', continueOnFail: false })
    const rules = [{ select: ['Build/**/*.bin'], exclude: ['**/temp/**'], rename: '{name}_{commit7}{ext}', dest: 'Artifacts/{date}', zip: { enabled: true, file: '{workspace}_{date}_{time}.zip' }, when: 'success' }]
    await post(url, '/api/artifact-rules', { name: 'ROM 打包', rules })
    await post(url, '/api/recipes', { name: 'Clean and Release Build', steps: [step('Clean', 'clean.bat'), step('Build', 'build.bat', '-r')], env: {}, timeoutMin: 180, artifacts: 'ROM 打包' })
    await post(url, '/api/recipes', { name: 'Debug Build', steps: [step('Build', 'build.bat', '-slow')], env: {}, timeoutMin: 180 })
    const page = await open(url, '#workspaces')
    await page.waitForFunction(() => document.querySelector('#workspace-list')?.innerText.includes('SamplePlatform-C'))
    await shot(page, 'build-runner/first-1.png')
    const goto = async (name) => { await page.evaluate((h) => { location.hash = h }, name); await page.waitForTimeout(500) }
    await goto('recipes')
    await page.selectOption('#edit-recipe', { label: 'Clean and Release Build' }).catch(() => {})
    await shot(page, 'build-runner/first-2.png')
    await page.click('[data-config="artifact-editor"]')
    await page.selectOption('#edit-artifact', { label: 'ROM 打包' }).catch(() => {})
    await shot(page, 'build-runner/artifacts-1.png')
    await goto('build')
    await page.locator('#build-workspaces').getByText('SamplePlatform-A').first().click()
    await page.locator('#recipe-pick').getByText('Clean and Release Build').first().click().catch(() => {})
    await shot(page, 'build-runner/first-3.png')
    // 一次成功、一次失敗、一次執行中
    const records = await (await fetch(`${url}/api/recipes`)).json()
    const recipe = (name) => records.result.find((r) => r.name === name)
    const submit = async (name, recipeName) => {
      await page.evaluate(() => { location.hash = 'build' })
      const rows = page.locator('#build-workspaces')
      for (const other of Object.keys(repos)) {
        const box = rows.locator('label, button, [role="checkbox"], [role="option"]').filter({ hasText: other }).first()
        const on = await box.evaluate((el) => el.matches('.is-active, .is-selected, .is-on, [aria-pressed="true"], [aria-checked="true"]') || !!el.querySelector('input:checked'))
        if (on !== (other === name)) await box.click()
      }
      await page.locator('#recipe-pick').getByText(recipe(recipeName).name).first().click()
      await page.waitForFunction(() => !document.querySelector('#dock-status').textContent.includes('檢查中'))
      await page.click('#start-build')
      await page.waitForFunction(() => location.hash.startsWith('#log'))
    }
    const settled = (count) => page.waitForFunction(async (n) => {
      const { result } = await (await fetch('/api/jobs')).json()
      return result.length === n && result.every((j) => !['queued', 'running', 'starting'].includes(j.state))
    }, count)
    await submit('SamplePlatform-A', 'Clean and Release Build')
    await settled(1)
    await submit('SamplePlatform-C', 'Clean and Release Build')
    await settled(2)
    await submit('SamplePlatform-B', 'Debug Build')
    await page.waitForFunction(() => document.querySelector('#log-output').innerText.includes('SampleIoDxe'))
    await shot(page, 'build-runner/first-4.png')
    await goto('overview')
    await shot(page, 'build-runner/overview-1.png')
  },

  async 'code-flow'() {
    const repo = join(src, 'sample-bios')
    cpSync(tool('Code-Flow', 'tests/sample/repo'), repo, { recursive: true })
    const unpack = (dir) => readdirSync(dir, { withFileTypes: true }).forEach((entry) => {
      const path = join(dir, entry.name)
      if (entry.isDirectory()) unpack(path)
      else if (entry.name === 'Makefile.txt') renameSync(path, join(dir, 'Makefile'))
    })
    unpack(join(repo, '_build'))
    git(stage, 'init', '-q', repo)
    git(repo, 'add', '.')
    git(repo, 'commit', '-q', '-m', 'Add sample platform')
    const url = await python(tool('Code-Flow', 'code_flow/web.py'), 18760)
    const page = await open(url)
    await page.click('[data-tab="pg-plat"]')
    await page.click('#btn-add')
    await page.fill('#f-name', 'PlatformA')
    await page.fill('#f-repo', repo)
    await page.fill('#f-build', '_build/PlatformA/DEBUG_SAMPLE')
    await page.evaluate(() => { const d = document.querySelector('#add-adv'); if (d.tagName === 'DETAILS') d.open = true })
    await page.fill('#f-fdf', 'PlatformA/PlatformA.fdf')
    await page.fill('#f-pkg', 'Override')
    await page.click('#add-ok')
    await page.waitForFunction(async () => {
      const { job, platforms } = await (await fetch('/api/platforms')).json()
      return platforms.length && job.state !== 'running' && job.id
    }, undefined, { timeout: 60000 })
    await page.keyboard.press('Escape')
    await page.waitForTimeout(1500)
    await page.reload()
    await page.click('[data-tab="pg-plat"]')
    await shot(page, 'code-flow/platform-1.png')
    await page.click('[data-tab="pg-flow"]')
    const add = async (name) => {
      await page.fill('#q', name)
      await page.locator('#results').getByText(name).first().click()
      await page.waitForTimeout(900)
    }
    await add('TimerDriverInitialize')
    await page.locator('#graph').focus()
    await page.evaluate(() => document.activeElement?.blur())
    await page.keyboard.press('Enter') // 展開下游
    await page.waitForTimeout(900)
    await page.click('#btn-fit')
    await shot(page, 'code-flow/flow-1.png')
    await page.click('#btn-clear').catch(() => {})
    await page.locator('#dlg-clear button, [role="dialog"] button').filter({ hasText: /清空|清除/ }).first().click({ timeout: 1500 }).catch(() => {})
    await page.evaluate(() => { const box = document.querySelector('#auto-boot'); if (!box.checked) box.click() })
    await add('TimerDriverInitialize')
    await page.click('#btn-fit')
    if (await page.locator('#detail').isHidden()) await page.click('#btn-right')
    await page.waitForTimeout(600)
    await page.click('#btn-fit')
    await shot(page, 'code-flow/trace-1.png')
    await page.click('#detail-close')
    await page.click('#btn-log')
    await page.setInputFiles('#log-file', tool('Code-Flow', 'tests/sample/bootlog.txt'))
    await page.waitForFunction(() => document.querySelector('#log-rows').innerText.includes('CpuDxe'))
    await page.click('#log-next')
    await page.click('#log-next')
    await shot(page, 'code-flow/log-1.png')
  },

  async 'git-ref-manager'() {
    const a = join(src, 'sample-bios-a')
    const b = join(src, 'sample-bios-b')
    const c = join(src, 'sample-bios-c')
    const bare = join(src, 'origin.git')
    sampleRepo(a, { 'README.md': 'Sample BIOS\n', 'OemPkg/OemPkg.dec': '[Defines]\n' })
    git(stage, 'clone', '-q', '--bare', a, bare)
    git(a, 'remote', 'add', 'origin', bare)
    for (const branch of ['release/1.0', 'feature/setup-menu']) {
      git(a, 'switch', '-q', '-c', branch, 'main')
      commit(a, `${branch.replace('/', '-')}.txt`, `Start ${branch}`)
    }
    git(a, 'switch', '-q', 'main')
    git(a, 'push', '-q', 'origin', '--all')
    for (const dir of [b, c]) git(stage, 'clone', '-q', bare, dir)
    // B、C 停在舊的位置；C 的 release/1.0 另外往前走，變成分岔
    commit(a, 'OemPkg/Setup.txt', 'Update setup defaults')
    git(a, 'switch', '-q', 'release/1.0')
    commit(a, 'OemPkg/Release.txt', 'Update release notes')
    git(a, 'switch', '-q', '-c', 'feature/boot-logo', 'main')
    commit(a, 'OemPkg/Logo.txt', 'Add boot logo')
    git(a, 'switch', '-q', 'main')
    git(a, 'push', '-q', 'origin', '--all')
    git(c, 'switch', '-q', '--detach', 'origin/release/1.0')
    commit(c, 'local.txt', 'Local release change')
    git(c, 'update-ref', 'refs/remotes/origin/release/1.0', 'HEAD')
    git(c, 'switch', '-q', 'main')
    for (const dir of [a, b, c]) git(dir, 'remote', 'set-url', 'origin', 'https://git.example.com/oem/sample-bios.git')
    const url = await powershell(tool('Git-Ref-Manager', 'Git-Ref-Manager-Web.ps1'), 18756)
    const page = await open(url)
    await fill(page, '#syncSrc', a)
    await page.locator('#syncSrc').press('Tab')
    const dst = page.locator('#dstList input[type="text"], #dstList input:not([type])')
    if (!(await dst.count())) await page.click('#addDst')
    await dst.first().fill(b)
    await dst.first().press('Tab')
    await page.click('#addDst')
    await dst.nth(1).fill(c)
    await dst.nth(1).press('Tab')
    await page.waitForFunction(() => !document.querySelector('#applyBtn').disabled, undefined, { timeout: 60000 })
    await shot(page, 'git-ref-manager/sync-1.png')
    await page.click('#expandAll')
    await page.locator('#previewCard').scrollIntoViewIfNeeded()
    await page.locator('#previewCard').evaluate((el) => el.scrollIntoView({ block: 'start' }))
    await shot(page, 'git-ref-manager/sync-2.png')
    await page.click('[data-tab="pg-fetch"]')
    await page.fill('#fetchA', a)
    await page.fill('#fetchB', b)
    await page.locator('#fetchB').press('Tab')
    await page.waitForFunction(() => !document.querySelector('#fetchBtn').disabled)
    await shot(page, 'git-ref-manager/fetch-1.png')
    await page.click('[data-tab="pg-wt"]')
    await page.fill('#wtSrc', a)
    await page.fill('#wtParent', join(src, 'worktrees'))
    mkdirSync(join(src, 'worktrees'), { recursive: true })
    await page.fill('#wtBranch', 'feature/fan-table')
    await page.locator('#wtBranch').press('Tab')
    await page.waitForFunction(() => !document.querySelector('#wtCreate').disabled)
    await shot(page, 'git-ref-manager/worktree-1.png')
  },

  async 'hlk-viewer'() {
    const url = await powershell(tool('HLK-Viewer', 'HLK-Web.ps1'), 18780)
    const hlkx = join(src, 'SamplePlatform.hlkx')
    run('python', [tool('HLK-Viewer', 'tests/make_fixture.py'), hlkx])
    const page = await open(url)
    const clearToasts = () => page.evaluate(() => document.querySelectorAll('.tb-toast').forEach((t) => t.remove()))
    // 結果檔：開檔後預設選第一個 FAIL，右邊是細節和 Log 清單
    await page.fill('#pathIn', hlkx)
    await page.click('#pathOpen')
    await page.waitForSelector('#v-results:not([hidden])')
    await page.waitForFunction(() => document.querySelectorAll('#resBody tr[data-i]').length > 0)
    await clearToasts()
    await shot(page, 'hlk-viewer/results-1.png')
    // 預覽 Te.wtl
    await page.click('#dPreview')
    await page.waitForSelector('#pvDlg[open]')
    await page.waitForTimeout(1500)
    await shot(page, 'hlk-viewer/log-1.png')
    await page.keyboard.press('Escape')
    // 勾兩個測試項 → 匯出對話框
    await page.locator('#resBody [data-ck]').nth(0).check()
    await page.locator('#resBody [data-ck]').nth(2).check()
    await page.click('#selExport')
    await page.waitForSelector('#exDlg[open]')
    await page.fill('#exDir', 'C:\\HLK-Logs')
    await page.waitForTimeout(300)
    await shot(page, 'hlk-viewer/export-1.png')
    await page.keyboard.press('Escape')
    // .hlkp 專案檔：錯誤分頁
    await page.evaluate((p) => fetch('/api/open', { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Toolbox-Request': '1' }, body: JSON.stringify({ path: p }) }), join(src, 'sample.hlkp'))
    await page.waitForTimeout(1000)
    await page.reload()
    await page.waitForSelector('#v-project:not([hidden])')
    await page.click('[data-tab="pv-errors"]')
    await page.waitForTimeout(300)
    await clearToasts()
    await shot(page, 'hlk-viewer/project-1.png')
  },

  async 'script-editor'() {
    const url = await powershell(tool('Script-Editor', 'Script-Web.ps1'), 18785)
    const page = await open(url)
    await page.waitForFunction(() => (document.querySelector('#svcText')?.textContent || '').includes('服務正常'))
    // 專案選單 → 從範例開始
    await page.click('#projBtn')
    await page.click('.tb-menu:not([hidden]) >> text=從範例開始…')
    await page.waitForSelector('#sampleList [data-sample]')
    await shot(page, 'script-editor/example-1.png')
    await page.click('[data-sample="quicktool"]')
    await page.waitForFunction(() => document.querySelectorAll('#taskList .se-task').length > 0)
    // 空白專案本來就有一個任務，要等對話框關閉才算範例載入完成（對話框開著時 Ctrl+S 沒有作用）
    await page.waitForFunction(() => !document.querySelector('#openDlg').open)
    // 範例開成未命名：先取名儲存，問題數才會變成「可以匯出」
    await page.keyboard.press('Control+s')
    await page.waitForSelector('#saveDlg[open]')
    await page.fill('#saveName', 'QuickTool')
    await page.click('#saveGo')
    await page.waitForFunction(() => !document.querySelector('#saveDlg').open)
    await page.waitForFunction(() => document.querySelector('#issuesBtn').textContent.includes('可以匯出'))
    // 選一個有參數的步驟，右邊顯示細節
    await page.click('.se-task[data-ti="3"] .se-step[data-si="0"] .se-step__name')
    await page.waitForFunction(() => !document.querySelector('#issuesBtn').textContent.includes('檢查中'))
    await page.waitForTimeout(400)
    await shot(page, 'script-editor/editor-1.png')
    await page.click('#previewBtn')
    await page.waitForSelector('#pvDlg[open]')
    await page.waitForFunction(() => /KB/.test(document.querySelector('#pvFoot').textContent))
    await page.waitForTimeout(300)
    await shot(page, 'script-editor/preview-1.png')
  },

  async 'key-manager'() {
    const keygen = join(gitUsrBin, 'ssh-keygen.exe')
    mkdirSync(join(home, '.ssh'), { recursive: true })
    mkdirSync(join(home, '.gnupg'), { recursive: true })
    for (const [name, comment] of [['id_ed25519_github', 'demo@example.com'], ['id_ed25519_sample_server', 'demo@sample-server']]) {
      run(keygen, ['-q', '-t', 'ed25519', '-N', '', '-C', comment, '-f', join(home, '.ssh', name)])
    }
    write(join(home, '.ssh', 'config'), 'Host github.com\n  HostName github.com\n  User git\n  IdentityFile ~/.ssh/id_ed25519_github\n')
    const gpg = join(gitUsrBin, 'gpg.exe')
    run(gpg, ['--batch', '--passphrase', '', '--quick-gen-key', 'Demo User <demo@example.com>', 'ed25519', 'sign', '2y'])
    const key = run(gpg, ['--list-secret-keys', '--with-colons']).match(/^fpr:+([0-9A-F]{40}):/m)[1]
    git(stage, 'config', '--global', 'user.signingkey', key)
    git(stage, 'config', '--global', 'commit.gpgsign', 'true')
    git(stage, 'config', '--global', 'tag.gpgsign', 'true')
    git(stage, 'config', '--global', 'gpg.program', 'C:/Program Files/Git/usr/bin/gpg.exe')
    mkdirSync(join(src, 'work', 'sample-app'), { recursive: true })
    git(join(src, 'work', 'sample-app'), 'init', '-q')
    const url = await python(tool('Key-Manager', 'web_server.py'), 18730)
    await post(url, '/api/save_git_profile', { args: [{ name: 'Sample Work', note: '工作用的 repo', folders: [join(src, 'work')], fields: { 'user.name': 'Demo User', 'user.email': 'demo.work@example.com', ssh_key: 'id_ed25519_sample_server' } }] })
    const page = await open(url)
    await page.waitForSelector('#main:not([hidden])')
    const view = async (name, file) => {
      await page.click(`[data-page="${name}"]`)
      await page.waitForTimeout(2500)
      if (file) await shot(page, file)
    }
    await view('dashboard', 'key-manager/overview-1.png')
    await view('ssh', 'key-manager/ssh-1.png')
    await view('gpg', 'key-manager/gpg-1.png')
    await view('git', 'key-manager/git-1.png')
    // 檢查生效值：Repo 在 Sample Work 的資料夾底下
    await page.click('#checkBtn')
    await page.waitForSelector('#check-dialog[open]')
    await page.fill('#checkPath', join(src, 'work', 'sample-app'))
    await page.click('#checkRun')
    await page.waitForFunction(() => document.querySelector('#checkOut table'))
    await page.waitForTimeout(400)
    await shot(page, 'key-manager/check-1.png')
    await page.keyboard.press('Escape')
    await page.waitForFunction(() => !document.querySelector('#check-dialog').open)
    // 備份與還原：上面儲存資料夾設定時留下的全域 .gitconfig 備份
    await view('backups')
    await page.click('#bakList [data-bak]')
    await page.waitForTimeout(800)
    await shot(page, 'key-manager/backups-1.png')
  },

  async 'cfg-manager'() {
    const from = join(src, 'sample-project')
    const to = join(src, 'new-pc', 'sample-project')
    const zips = join(stage, 'backup')
    for (const name of ['AGENTS.md', '.agents/skills/build/SKILL.md', '.agents/skills/review/SKILL.md', '.claude/settings.json', '.codex/config.toml', 'opencode.json']) write(join(from, name), '{}\n')
    write(join(to, 'AGENTS.md'), '# old\n')
    mkdirSync(zips, { recursive: true })
    const url = await powershell(tool('Agents-Cfg-Manager', 'Agents-Cfg-Manager-Web.ps1'), 18712)
    const items = ['AGENTS.md', '.agents', '.claude', '.codex', 'opencode.json'].map((path) => ({ path, enabled: true, exclude: [] }))
    await post(url, '/api/profiles/last', { data: { sourceRoot: from, label: 'sample-project', items, includeAuth: false, zipDir: zips, namePattern: 'agents-cfg_<label>.zip', targetRoot: to, copyTargetRoot: to, restoreMode: 'other' } })
    const page = await open(url)
    // 打包頁：填好就自動預覽，執行鈕亮起代表預覽完成
    await page.waitForFunction(() => !document.querySelector('#packRun').disabled)
    await page.waitForFunction(() => (document.querySelector('#svcText')?.textContent || '').includes('服務正常'))
    await shot(page, 'cfg-manager/pack-1.png')
    await page.click('#packRun')
    await page.click('dialog[open] [data-tb-accept]')
    let zip
    for (let i = 0; i < 50 && !zip; i++) { zip = readdirSync(zips).find((f) => f.endsWith('.zip')); await page.waitForTimeout(200) }
    if (!zip) throw new Error('打包沒有產生 ZIP')
    // 還原頁：從「最近的 ZIP」挑剛剛那包，還原到另一個資料夾
    await page.click('[data-tab="pg-restore"]')
    await page.click('#recentZips [data-rz]')
    await page.waitForFunction(() => !document.querySelector('#restoreRun').disabled)
    await shot(page, 'cfg-manager/restore-1.png')
    await page.click('[data-tab="pg-copy"]')
    await page.waitForFunction(() => !document.querySelector('#copyRun').disabled)
    await shot(page, 'cfg-manager/deploy-1.png')
    await page.click('[data-tab="pg-log"]')
    await page.waitForSelector('[data-redo]')
    await shot(page, 'cfg-manager/log-1.png')
  },

  async 'kvm-scope'() {
    const data = env.BIOS_AUTOMATION_DATA
    // 用核心模組寫一段假的開機 log，不開任何序列埠
    const seed = join(stage, 'seed.py')
    write(seed, `
import sys, time
sys.path.insert(0, sys.argv[1])
from kvm_scope.core.capture import CaptureManager
from kvm_scope.core.storage import Storage
class Port:
    def __init__(self, items): self.items = items
    def read(self, n): return self.items.pop(0) if self.items else b""
    def close(self): pass
lines = ["SEC: Sample Platform start", "PEI: Memory init done (16384 MB)", "Loading PEIM PlatformPei.efi", "DXE: Core entry",
         "Loading driver CpuDxe.efi", "Loading driver TimerDxe.efi", "Loading driver SetupDxe.efi",
         "WARN: SampleIoDxe retry 1", "Loading driver SampleIoDxe.efi", "BDS: Boot option 1 - UEFI Shell", "Shell> ver", "UEFI Interactive Shell v2.2"]
manager = CaptureManager(Storage(sys.argv[2]))
items = [(line + "\\r\\n").encode() for line in lines]
meta = manager.start("sample-sut-1", "log", "cold boot", lambda: Port(items), {"device": "COM5"})
limit = time.monotonic() + 20
while items and time.monotonic() < limit: time.sleep(0.05)
time.sleep(0.3)
manager.stop(meta["session_id"])
`)
    run('python', [seed, join(app, 'tools', 'KVM-Scope'), data])
    // 模擬的擷取卡：一張自己畫的 UEFI Shell 畫面
    const screen = await browser.newPage({ viewport: { width: 1920, height: 1080 } })
    await screen.setContent(`<body style="margin:0;background:#000;color:#d8d8d8;font:26px/1.45 Consolas,monospace;padding:36px 44px;white-space:pre">UEFI Interactive Shell v2.2
EDK II
UEFI v2.80 (Sample Platform, 0x00010000)
Mapping table
      FS0: Alias(s):HD0a0b:;BLK1:
          PciRoot(0x0)/Pci(0x14,0x0)/USB(0x0,0x0)/HD(1,GPT)
     BLK0: Alias(s):
          PciRoot(0x0)/Pci(0x14,0x0)/USB(0x0,0x0)

Press <span style="color:#ffff55">ESC</span> in 1 seconds to skip <span style="color:#ffff55">startup.nsh</span> or any other key to continue.
<span style="color:#ffff55">Shell&gt;</span> ver
UEFI Interactive Shell v2.2
EDK II
UEFI v2.80 (Sample Platform, 0x00010000)
<span style="color:#ffff55">Shell&gt;</span> _</body>`)
    writeFileSync(join(stage, 'screen.jpg'), await screen.screenshot({ type: 'jpeg', quality: 90 }))
    await screen.close()
    const sim = join(stage, 'sim.py')
    write(sim, `
import sys, time
sys.path.insert(0, sys.argv.pop(1))
FRAME = open(sys.argv.pop(1), "rb").read()
from kvm_scope.core import mf, video
from kvm_scope import web
FORMAT = {"index": 0, "fourcc": "MJPG", "width": 1920, "height": 1080, "fps": 60.0}
class Capture:
    def __init__(self): self.pid, self.format, self.formats, self.stats, self.dead = 1, dict(FORMAT), [dict(FORMAT)], None, False
    def read(self):
        time.sleep(1 / 30)
        if self.dead: raise mf.MfError("closed")
        return FRAME
    def close(self): self.dead = True
    shutdown = close
video.use_worker = lambda: True
video.video_worker.open_capture = lambda index, **options: Capture()
mf.available = lambda: True
mf.list_capture_devices = lambda: [{"index": 0, "name": "USB Video", "link": "sample"}]
sys.exit(web.main(sys.argv[1:]))
`)
    const url = await start('python', [sim, join(app, 'tools', 'KVM-Scope'), join(stage, 'screen.jpg'), '--port', '18820', '--data-dir', data], stage)
    await post(url, '/api/suts', { sut_id: 'sample-sut-1', name: 'Sample Platform 1', topology: 'kvm_only', ports: {}, note: '桌上型樣品' })
    await post(url, '/api/suts', { sut_id: 'sample-sut-2', name: 'Sample Platform 2', topology: 'kvm_only', ports: {}, note: '筆電樣品' })
    await post(url, '/api/permission', { sut_id: 'sample-sut-1', level: 'console_hid' })
    const page = await open(url, '#overview')
    // 畫面上不出現這台電腦接的裝置名稱與識別碼
    const go = async (hash, wait = 800) => { await page.evaluate((h) => { location.hash = h }, hash); await page.waitForTimeout(wait) }
    const section = (id) => page.locator(`#${id}`).evaluate((el) => el.scrollIntoView({ block: 'start' }))
    await page.waitForTimeout(2500)
    await shot(page, 'kvm-scope/overview-1.png')
    await go('settings')
    const nav = async (id) => { await page.locator(`#settings-nav [data-set="${id}"], #settings-nav a[href="#${id}"], #settings-nav [data-go="${id}"]`).first().click({ timeout: 2000 }).catch(() => section(id)); await page.waitForTimeout(600) }
    await nav('set-sut')
    await shot(page, 'kvm-scope/mcp-1.png')
    await page.click('#sut-add')
    await page.fill('#sut-id', 'sample-sut-3')
    await page.fill('#sut-name', 'Sample Platform 3')
    await shot(page, 'kvm-scope/hardware-1.png')
    await page.keyboard.press('Escape')
    await page.locator('#sut-rows').getByRole('button', { name: '更多' }).first().click()
    await page.getByText('編輯', { exact: true }).first().click()
    await page.locator('#sut-guard-on').scrollIntoViewIfNeeded()
    await shot(page, 'kvm-scope/mcp-2.png')
    await page.keyboard.press('Escape')
    await nav('set-hid')
    await page.selectOption('#hid-backend', 'ch9329')
    await page.fill('#hid-port', 'COM10').catch(() => {})
    await shot(page, 'kvm-scope/hid-1.png')
    await nav('set-diag')
    await shot(page, 'kvm-scope/hardware-4.png')
    await nav('set-modules')
    await page.click('#ocr-open')
    await page.waitForTimeout(600)
    await shot(page, 'kvm-scope/ocr-1.png')
    await page.keyboard.press('Escape')
    await go('records')
    await page.selectOption('#log-session', { index: 1 }).catch(() => page.selectOption('#log-session', { index: 0 }))
    await page.fill('#log-pattern', 'Loading driver')
    await page.locator('#log-pattern').press('Enter')
    await page.waitForTimeout(1200)
    await shot(page, 'kvm-scope/hardware-2.png')
    await post(url, '/api/video/open', { index: 0 })
    await go('bench', 2000)
    await page.click('#vid-settings')
    await page.waitForTimeout(1200)
    await shot(page, 'kvm-scope/hardware-3.png')
    await page.keyboard.press('Escape')
    await page.click('#kvm-start')
    await page.waitForSelector('#kvm-bar', { state: 'visible' })
    await shot(page, 'kvm-scope/control-1.png')
    const record = () => page.locator('#kvm-bar [data-rec="toggle"]').evaluate((el) => el.click())
    await record()
    await page.waitForTimeout(3000)
    await shot(page, 'kvm-scope/recording-1.png')
    await record()
    await page.waitForTimeout(1000)
    await page.click('#kvm-keys')
    await page.waitForSelector('#kvm-keypanel', { state: 'visible' })
    await page.click('#kvm-keys-tabs [data-tab="windows"]')
    await shot(page, 'kvm-scope/control-2.png')
    await page.click('#kvm-keys-tabs [data-tab="common"]')
    await page.click('#kvm-keys-float')
    await shot(page, 'kvm-scope/control-4.png')
    await page.click('#kvm-fs')
    await page.waitForFunction(() => document.fullscreenElement)
    await page.mouse.move(700, 300)
    await shot(page, 'kvm-scope/control-5.png')          // 滑鼠停在最上緣，控制列會打開
    await page.evaluate(() => document.exitFullscreen())
    await page.waitForTimeout(600)
    await page.click('#kvm-keys-float')
    await page.click('#kvm-keys-tabs [data-tab="mine"]')
    await page.click('#kvm-mine-add')
    await page.waitForSelector('#dlg-combo', { state: 'visible' })
    await shot(page, 'kvm-scope/control-3.png')
    await page.keyboard.press('Escape')
    await page.locator('#dlg-combo').evaluate((el) => el.close?.())
    await page.click('#kvm-paste')
    await page.fill('#paste-text', 'fs0:\ndir\n')
    await shot(page, 'kvm-scope/ocr-3.png')
    await page.locator('#dlg-paste').evaluate((el) => el.close?.())
    await page.click('#kvm-stop')
  }
}

// ---------------- 主流程 ----------------
const names = wanted.length ? wanted : Object.keys(recipes)
for (const name of names) if (!recipes[name]) throw new Error(`沒有這個工具：${name}（可用：${Object.keys(recipes).join('、')}）`)
const edge = ['C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe', 'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe', 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe'].find(existsSync)
if (!edge) throw new Error('找不到 Edge 或 Chrome。')
try {
  prepareStage()
  browser = await chromium.launch({ executablePath: edge, headless: true })
  for (const name of names) {
    console.log(`— ${name}`)
    try { await recipes[name]() } catch (error) {
      console.error(`✗ ${name}：${error.message}`)
      process.exitCode = 1
      const page = browser.contexts().at(-1)?.pages()[0]
      if (page && args.includes('--keep')) await page.screenshot({ path: join(stage, `error-${name}.png`) }).catch(() => {})
    }
    for (const context of browser.contexts()) await context.close()
    stopAll()
  }
} finally {
  await browser?.close()
  stopAll()
  if (!args.includes('--keep')) removeStage()
}
