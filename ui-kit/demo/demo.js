/* ui-kit 4.0 示範頁的互動（不屬於 ui-kit） */
(function () {
  'use strict';
  var STYLE_NAMES = { lite: 'A1 液態玻璃・輕量', liquid: 'A2 液態玻璃', flat: 'B 簡潔扁平', pro: 'C 深色專業', soft: 'D 柔光', aurora: 'E 極光',
    brutal: 'F 粗框', term: 'G 終端機', paper: 'H 紙本', neon: 'I 霓虹', tonal: 'J 色塊', classic: '3.x 原樣' };
  var $ = function (s) { return document.querySelector(s); };

  /* ---- 風格、深淺色、強調色 ---- */
  var chipsBox = $('#styleChips');
  chipsBox.innerHTML = TbTheme.styles.map(function (s) { return '<button class="tb-chip" data-value="' + s + '">' + STYLE_NAMES[s] + '</button>'; }).join('');
  var styleChips = tbChips(chipsBox, { mode: 'single', onChange: function (v) { TbTheme.setStyle(v[0]); } });
  var sw = $('#swatches');
  sw.innerHTML = TbTheme.accents.map(function (a) { return '<button class="tb-swatch" data-accent="' + a + '" title="' + a + '"></button>'; }).join('');
  sw.addEventListener('click', function (e) { var b = e.target.closest('.tb-swatch'); if (b) TbTheme.setAccent(b.dataset.accent); });
  $('#modeSeg').addEventListener('click', function (e) { var b = e.target.closest('[data-mode]'); if (b) TbTheme.set(b.dataset.mode); });
  $('#modeBtn').addEventListener('click', function () { TbTheme.set(TbTheme.get().resolved === 'dark' ? 'light' : 'dark'); });
  function syncTheme() {
    var t = TbTheme.get();
    styleChips.set([t.style]);
    document.querySelectorAll('#modeSeg [data-mode]').forEach(function (b) { b.setAttribute('aria-pressed', b.dataset.mode === t.mode ? 'true' : 'false'); });
    sw.querySelectorAll('.tb-swatch').forEach(function (b) { b.setAttribute('aria-pressed', b.dataset.accent === t.accent ? 'true' : 'false'); });
  }
  document.addEventListener('tb-theme-change', syncTheme);
  syncTheme();

  /* ---- 側欄跟著捲動 ---- */
  var content = $('#content'), navs = document.querySelectorAll('#nav .tb-nav__item');
  content.addEventListener('scroll', function () {
    var cur = null;
    document.querySelectorAll('.demo-sec').forEach(function (s) { if (s.offsetTop - content.scrollTop < 120) cur = s.id; });
    navs.forEach(function (a) { if (a.getAttribute('href') === '#' + cur) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current'); });
  });

  /* ---- 基本元件 ---- */
  tbTabs('#tabsA', { key: 'demo-a' });
  tbTabs('#tabsB', { key: 'demo-b' });
  tbContext('#ctx', { key: 'demo-sut', onChange: function (v) { tbToast('目前 SUT 改成 ' + v, { kind: 'info' }); } });
  tbMenu('#menuBtn', [
    { group: '動作' },
    { label: '重新命名', icon: 'signature', kbd: 'F2' },
    { label: '複製一份', icon: 'copy' },
    { label: '依名稱排序', checked: true },
    '-',
    { label: '刪除', icon: 'trash-2', danger: true }
  ], { onSelect: function (it) { tbToast('選了「' + it.label + '」'); } });
  tbChips('#chipsMulti', { mode: 'multi', onChange: function (v) { tbToast('篩選：' + (v.join('、') || '全部'), { ttl: 1500 }); } }).set([]);
  tbChips('#chipsSingle', { mode: 'single' });
  tbChips('#chipsStatic', { mode: 'static', onRemove: function (v) { tbToast('移除 ' + v); } });
  TbDirPicker.attachRecent('#f2', 'demo-out');
  if (!TbDirPicker.recent('demo-out').length) { TbDirPicker.remember('demo-out', 'D:\\Work\\Output\\Nightly'); TbDirPicker.remember('demo-out', 'D:\\Work\\Output'); }
  $('#browse').addEventListener('click', function () {
    var fake = { '': { current: '', parent: null, items: [{ name: 'C:\\', path: 'C:\\' }, { name: 'D:\\', path: 'D:\\' }] },
      'D:\\': { current: 'D:\\', parent: '', items: [{ name: 'Work', path: 'D:\\Work' }, { name: 'Repos', path: 'D:\\Repos', hasGit: true }] },
      'D:\\Work': { current: 'D:\\Work', parent: 'D:\\', items: [{ name: 'Output', path: 'D:\\Work\\Output' }] } };
    TbDirPicker.open({ title: '選擇輸出資料夾', recentKey: 'demo-out', fetchDir: function (p) { return fake[p] || { current: p, parent: 'D:\\', items: [] }; } })
      .then(function (p) { if (p) { $('#f2').value = p; } });
  });

  /* ---- 對話框 ---- */
  $('#dConfirm').onclick = function () { tbConfirm({ title: '套用設定？', message: '會覆蓋目前的 opencode.json。' }).then(function (ok) { tbToast(ok ? '已套用' : '已取消', { kind: ok ? 'ok' : 'info' }); }); };
  $('#dDanger').onclick = function () { tbConfirm({ title: '刪除這個設定檔？', message: '刪除後無法復原。', accept: '刪除', danger: true }).then(function (ok) { if (ok) tbToast('已刪除', { kind: 'ok', action: { label: '復原', onClick: function () { tbToast('已復原', { kind: 'ok' }); } } }); }); };
  $('#dAlert').onclick = function () { tbAlert({ title: '找不到 Python', message: '請到「設定」指定 Python 路徑。' }); };
  $('#dPrompt').onclick = function () {
    tbPrompt({ title: '另存配方', label: '配方名稱', placeholder: '例如：夜間建置', validate: function (v) { return !v.trim() ? '名稱不能空白' : /[\\/:*?"<>|]/.test(v) ? '不能有 \\ / : * ? " < > |' : ''; } })
      .then(function (v) { if (v != null) tbToast('已存成「' + v + '」', { kind: 'ok' }); });
  };
  $('#dCopy').onclick = function () { tbPrompt({ title: '公開金鑰', label: 'id_ed25519.pub', value: 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExampleKeyOnly demo@toolbox', readOnly: true, mono: true }); };
  var md = $('#dlgMd');
  tbDialog(md, { beforeClose: function (why) { return why === 'accept' || !$('#rn').value || (askDiscard(), false); } });
  function askDiscard() {
    tbConfirm({ title: '捨棄輸入的內容？', accept: '捨棄', danger: true }).then(function (ok) { if (ok) { $('#rn').value = ''; tbDialog(md).close('cancel'); } });
  }
  document.addEventListener('click', function (e) {
    var b = e.target.closest('[data-open]'); if (!b) return;
    tbDialog('#' + b.dataset.open).open().then(function (v) { if (v === 'ok') tbToast('按了主要按鈕', { kind: 'ok' }); });
  });

  /* ---- 通知 ---- */
  var MSG = { ok: '設定已儲存', info: '有新版本 1.3.0 可以更新', warn: 'Python 版本偏舊（3.9）', danger: '建置失敗：找不到 EDK2 路徑' };
  document.querySelectorAll('[data-toast]').forEach(function (b) { b.onclick = function () { tbToast(MSG[b.dataset.toast], { kind: b.dataset.toast }); }; });
  $('#tLoad').onclick = function () {
    var t = tbToast('下載 HLK 套件中… 0%', { kind: 'load' }), p = 0;
    var iv = setInterval(function () { p += 20; if (p >= 100) { clearInterval(iv); t.update('下載完成', { kind: 'ok', ttl: 3000 }); } else t.update('下載 HLK 套件中… ' + p + '%'); }, 500);
  };
  $('#tAct').onclick = function () { tbToast('已打包 MyPlatform_1.2.3.zip', { kind: 'ok', ttl: 6000, action: { label: '開啟資料夾', onClick: function () { tbToast('（示範）開啟資料夾'); } } }); };

  /* ---- log ---- */
  var n = 0, SAMPLE = ['INFO  Build start: MyPlatform', 'Processing meta-data .....', 'WARN  Unused variable in Fan.c(88)', 'Building ... PciBus.inf [X64]',
    'ERROR Assert in PciBus.c(512)', 'INFO  Generating FV', 'Done.'];
  function fake(cursor) {
    var c = cursor || 0, lines = [];
    for (var i = 0; i < 3; i++) { lines.push('[' + new Date().toLocaleTimeString() + '] ' + SAMPLE[(c + i) % SAMPLE.length]); }
    return Promise.resolve({ lines: lines, cursor: c + 3, status: '游標 ' + (c + 3) });
  }
  var logA = tbLogView('#logA', { key: 'demo', fetch: fake, interval: 600, autoStart: false, downloadUrl: '#' });
  logA.append(['INFO  按「開始產生」看即時輸出', 'WARN  往上捲會自動暫停跟隨', 'ERROR 搜尋框可以用正規表示式']);
  $('#logStart').onclick = logA.start; $('#logStop').onclick = logA.stop; $('#logClear').onclick = logA.clear;
  var logB = tbLogView('#logB', { lineNumbers: false, emptyText: 'UART 輸出' });
  logB.append(['UEFI firmware (version 1.2.3)', 'POST code 0xB2', 'WARN  PCIe link retrain', 'Boot0001: Windows Boot Manager']);

  /* ---- 背景工作 ---- */
  var jobs = 0;
  function addJob() {
    jobs += 1;
    var p = 0, id = 'job-' + jobs;
    var j = tbJob('#jobs', { id: id, title: 'Build MyPlatform #' + jobs, state: 'queued', step: '等待前一個工作',
      onCancel: function () { clearInterval(iv); j.update({ state: 'stopped', step: '使用者停止' }); },
      log: function (c) { return fake(c); } });
    var iv = setInterval(function () {
      if (j.get().state === 'queued') { j.update({ state: 'running', startedAt: Date.now(), progress: 0, step: '第 1／5 步' }); return; }
      p += 8;
      if (p >= 100) { clearInterval(iv); j.update({ state: jobs % 2 ? 'success' : 'failed', progress: 100, step: jobs % 2 ? '完成' : 'PciBus.c 編譯失敗' }); return; }
      j.update({ progress: p, step: '第 ' + Math.min(5, 1 + Math.floor(p / 20)) + '／5 步' });
    }, 700);
  }
  $('#jobAdd').onclick = addJob;
  addJob();
  tbJob('#jobs', { title: 'Flash SUT-B', state: 'unknown', step: '連線中斷，結果不明' });

  /* ---- 版面 ---- */
  tbSplit('#splitA', { key: 'demo' });
  tbSubnav('#settingsA', { key: 'demo-set' });

  /* ---- 清單與拖放 ---- */
  function showOrder() { $('#sortOut').textContent = '左：' + tbSortable_order('#sortA') + '　右：' + tbSortable_order('#sortB'); }
  function tbSortable_order(sel) { return Array.prototype.map.call(document.querySelectorAll(sel + ' > .tb-sort-item'), function (x) { return x.querySelector('.tb-sort-item__main').textContent; }).join(' → ') || '（空）'; }
  tbSortable('#sortA', { group: 'steps', onChange: showOrder });
  tbSortable('#sortB', { group: 'steps', onChange: showOrder });
  showOrder();
  var drop = tbDrop('#dropA', { accept: ['.xlsx'], max: 2, multiple: true, onFiles: function (fs) {
    $('#dropOut').textContent = fs.map(function (f, i) { return (i ? '上版：' : '新版：') + f.name; }).join('　');
    drop.setBusy(true); var p = 0;
    var iv = setInterval(function () { p += 25; drop.setProgress(p); if (p >= 100) { clearInterval(iv); drop.setBusy(false); drop.setProgress(null); tbToast('比對完成', { kind: 'ok' }); } }, 300);
  } });
})();
