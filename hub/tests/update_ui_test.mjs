// 由 update_test.py ui 呼叫：Edge 無頭模式操作測試用 Hub 的介面。參數：Hub 網址、假 GitHub 網址、測試資料夾
import { spawn } from 'node:child_process';
import { writeFileSync } from 'node:fs';
const [hub, gh, dir] = process.argv.slice(2);
const port = Number(new URL(hub).port) + 5;
const edge = spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', ['--headless=new', `--remote-debugging-port=${port}`, `--user-data-dir=${dir}\\edge`, '--no-first-run', '--disable-extensions', '--window-size=1280,900', 'about:blank'], { stdio: 'ignore' });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let failed = 0;
const ck = (name, ok, info = '') => { console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? ' ' + JSON.stringify(info).slice(0, 400) : '')); if (!ok) { failed++; console.log('   ', JSON.stringify(info).slice(0, 900)); } };
let page;
for (let i = 0; i < 80 && !page; i++) { await sleep(250); try { page = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === 'page'); } catch { } }
if (!page) { console.log('Edge 沒有啟動'); process.exit(1); }
const ws = new WebSocket(page.webSocketDebuggerUrl); await new Promise((r) => { ws.onopen = r; });
let seq = 0; const waits = new Map(); const errors = [];
ws.onmessage = (m) => { const d = JSON.parse(m.data); if (d.id) { waits.get(d.id)?.(d); waits.delete(d.id); } else if (d.method === 'Runtime.exceptionThrown') errors.push(d.params.exceptionDetails.exception?.description || d.params.exceptionDetails.text); };
const send = (method, params = {}) => new Promise((r) => { waits.set(++seq, r); ws.send(JSON.stringify({ id: seq, method, params })); });
const ev = async (expression) => { const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }); if (r.result.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description); return r.result.result.value; };
const until = async (expression, s = 15) => { const end = Date.now() + s * 1000; let v; do { v = await ev(expression); if (v) return v; await sleep(100); } while (Date.now() < end); return v; };
const shot = async (n) => writeFileSync(`${dir}\\${n}.png`, Buffer.from((await send('Page.captureScreenshot')).result.data, 'base64'));
const shown = (id) => `(() => { const e = document.getElementById('${id}'); return !!e && e.getClientRects().length > 0; })()`;
const text = (id) => `document.getElementById('${id}').innerText`;
// 用真的滑鼠點，才測得到有沒有被別的東西蓋住
const click = async (expr) => {
  const p = await until(`(() => { const e = ${expr}; if (!e || e.disabled) return null; e.scrollIntoView({ block: 'center' }); const b = e.getBoundingClientRect(); return b.width ? { x: b.x + b.width / 2, y: b.y + b.height / 2 } : null; })()`, 10);
  if (!p) throw new Error('點不到 ' + expr);
  for (const type of ['mousePressed', 'mouseReleased']) await send('Input.dispatchMouseEvent', { type, ...p, button: 'left', clickCount: 1 });
};
const id = (x) => `document.getElementById('${x}')`;
const button = (root, label) => `[...document.querySelectorAll('${root} button')].find((b) => b.innerText.trim().startsWith('${label}') && b.getClientRects().length)`;
const metrics = `document.getElementById('dashMetrics').innerText`;
const net = (m) => fetch(`${gh}/ctl/${m}`);
const progress = async () => (await fetch(`${hub}/api/tools/update/progress`)).json();
const version = async (t) => (await (await fetch(`${hub}/api/tools`)).json()).tools.find((x) => x.id === t).version;
const toast = (t) => `document.body.innerText.includes('${t}')`;
try {
  await send('Runtime.enable'); await send('Page.enable'); await send('Network.enable');
  await send('Page.navigate', { url: hub + '/?page=dash' });
  // Hub 選單的鍵盤操作：選完、取消確認或按 Tab 之後，焦點回到原本的地方
  const key = async (k, code, modifiers = 0) => { for (const type of ['keyDown', 'keyUp']) await send('Input.dispatchKeyEvent', { type, key: k, code: k, windowsVirtualKeyCode: code, modifiers, ...(k === 'Enter' && type === 'keyDown' ? { text: '\r' } : {}) }); };
  const menuOpen = `!!document.querySelector('.hub-menu')`, focused = `document.activeElement.id`;
  await until(shown('hubCard'));
  await ev(`${id('hubCard')}.focus()`); await key('Enter', 13); await until(menuOpen);
  await ev(`[...document.querySelectorAll('.hub-menu__item')].at(-1).focus()`); await key('Enter', 13); await until(shown('confirmCancel'), 5); await key('Escape', 27);
  ck('取消關閉 HUB 後焦點回到 Hub 選單', await until(`${focused} === 'hubCard'`, 5), await ev(focused));
  await key('Enter', 13); await until(menuOpen); await key('Tab', 9, 8);
  ck('Shift+Tab 關閉選單並移到前一個', !await ev(menuOpen) && await ev(focused) === 'navSettings', await ev(focused));
  // 總覽：Hub 有新版
  ck('總覽提示 Hub 新版', await until(shown('hubNotice'), 25) && /9\.9\.9/.test(await ev(text('hubNoticeText'))), await ev(text('hubNoticeText')));
  ck('可以更新的數字包含 Hub', /Hub v9\.9\.9/.test(await until(`/Hub v9/.test(${metrics}) && ${metrics}`)), await ev(metrics)); await shot('1-dash');
  await click(id('hubNoticeOpen'));
  ck('前往更新到設定 › 關於', await until(`${shown('pageSettings')} && !document.querySelector('[data-set-panel="about"]').hidden`), await ev('location.href')); await shot('2-about');
  // 工作記錄讀不到
  await click(id('navDash')); ck('讀得到時顯示 0', /沒有失敗/.test(await until(`/沒有失敗/.test(${metrics}) && ${metrics}`)), await ev(metrics));
  await send('Network.setBlockedURLs', { urls: ['*/api/activity*'] });
  ck('讀不到時不顯示 0', await until(`/讀不到，不代表沒有失敗/.test(${metrics}) && !/沒有失敗$/m.test(${metrics}.replace('讀不到，不代表沒有失敗', ''))`, 20), await ev(metrics)); await shot('3-activity-error');
  await send('Network.setBlockedURLs', { urls: [] }); ck('恢復後改回數字', await until(`!/讀不到/.test(${metrics})`, 20), await ev(metrics));
  // 更新工具：長條、切頁、取消
  await net('slow/150'); await click(id('navManage'));
  const before = await version('build-runner');
  await click(`[...document.querySelectorAll('#pageManage .hub-library-row')].filter((r) => /build.?runner/i.test(r.innerText)).flatMap((r) => [...r.querySelectorAll('button')]).find((b) => /^更新/.test(b.innerText.trim()))`);
  await click(id('confirmOk')); ck('更新時出現進度長條', await until(shown('installBar')), await ev(text('installBar')));
  ck('長條顯示百分比', await until(`/\\d+%/.test(${text('installBar')})`), await ev(text('installBar'))); ck('沒有鎖住畫面的視窗', !(await ev(`!!document.querySelector('dialog[open]')`))); await shot('4-strip');
  for (const [nav, pg] of [['navDash', 'pageDash'], ['navSettings', 'pageSettings'], ['navManage', 'pageManage']]) { await click(id(nav)); ck('更新時切到 ' + pg, await until(`${shown(pg)} && ${shown('installBar')}`)); }
  await click(id('installBarCancel'));
  ck('取消後說明版本沒有變', await until(toast('已取消更新'), 10)); await shot('5-cancelled'); ck('取消後長條消失', await until(`!${shown('installBar')}`)); ck('取消後版本不變', (await progress()).job.state === 'canceled' && await version('build-runner') === before, before);
  // 安裝多個
  await net('slow/300'); await click(button('#pageManage', '安裝多個')); ck('安裝多個的視窗', await until(shown('updateAllDialog')) && /安裝多個工具/.test(await ev(text('updateAllTitle'))));
  await until(`!/檢查中/.test(${text('updateAllList')})`, 20); ck('預設不勾選、不能開始', await ev(`${id('updateAllStart')}.disabled`)); await click(id('updateAllAll'));
  ck('全選只選能裝的', /安裝 2 個工具/.test(await until(`/安裝 2/.test(${text('updateAllStart')}) && ${text('updateAllStart')}`)), [await ev(text('updateAllStart')), await ev(text('updateAllList'))]); await shot('6-many');
  await click(id('updateAllStart')); ck('清單顯示安裝中', await until(`/安裝中/.test(${text('updateAllList')})`), await ev(text('updateAllList'))); await shot('7-queue');
  await click(id('updateAllClose')); ck('關掉視窗後長條顯示第幾個', await until(`${shown('installBar')} && /1 \\/ 2/.test(${text('installBar')})`), await ev(text('installBar')));
  await click(id('installBarList')); ck('查看清單', await until(shown('updateAllDialog'))); await click(id('updateAllClose'));
  ck('第一個裝完換第二個', await until(`/2 \\/ 2/.test(${text('installBar')})`, 30), await ev(text('installBar'))); await click(id('installBarCancel'));
  ck('取消清單後有摘要', await until(toast('完成 1 個，取消 1 個'), 15)); await shot('8-queue-cancelled'); ck('清單的狀態', (await progress()).queue.rows.map((r) => r.state).join() === 'done,cancel', (await progress()).queue.rows);
  // 更新 Hub：視窗裡可以取消
  await click(id('navDash')); await click(id('hubNoticeOpen')); await click(id('hubUpdate')); await click(id('confirmOk'));
  ck('更新 Hub 用視窗', await until(`${shown('installProgress')} && !${id('installCancel')}.disabled`), await ev(text('installProgress'))); await shot('9-hub'); await click(id('installCancel'));
  ck('取消 Hub 更新', await until(`!${id('installProgress')}.open`) && (await progress()).job.state === 'canceled', (await progress()).job);
  ck('頁面沒有程式錯誤', !errors.length, errors);
} catch (e) { failed++; console.log('FAIL 介面測試中斷'); console.log('   ', e.stack); await shot('error'); }
finally { await Promise.race([send('Browser.close'), sleep(3000)]); edge.kill(); }
process.exit(failed ? 1 : 0);
