// Dev-Toolbox Hub 前端（ui-kit 4.0）。只與 Hub 後端（同 origin）通訊；工具畫面由 iframe 承載。
'use strict';

const $ = (id) => document.getElementById(id);
const els = {
  nav: $('toolNav'), navSettings: $('navSettings'), navDash: $('navDash'),
  hubVersion: $('hubVersion'), hubInfo: $('hubInfo'),
  pageTool: $('pageTool'), pageSettings: $('pageSettings'), pageDash: $('pageDash'),
  dashGrid: $('dashGrid'), dashSummary: $('dashSummary'), dashRefresh: $('dashRefresh'),
  dashActs: $('dashActs'), btnStart: $('btnStart'), toolNote: $('toolNote'),
  side: $('hubSide'), sideToggle: $('sideToggle'),
  toolIcon: $('toolIcon'), toolName: $('toolName'), toolBadge: $('toolBadge'), toolStatus: $('toolStatus'),
  toolUpdate: $('toolUpdate'), hubUpdate: $('hubUpdate'),
  btnStop: $('btnStop'), btnReload: $('btnReload'), btnPopout: $('btnPopout'),
  frameBox: $('frameBox'), placeholder: $('placeholder'),
  phIcon: $('phIcon'), phTitle: $('phTitle'), phDesc: $('phDesc'), phMeta: $('phMeta'),
  phCallout: $('phCallout'), phHint: $('phHint'), phStart: $('phStart'),
  swatches: $('swatches'), bgSeg: $('bgSeg'), pySources: $('pySources'), pyManual: $('pyManual'), pyPath: $('pyPath'),
  pyCheck: $('pyCheck'), pyResult: $('pyResult'), pySaved: $('pySaved'), pySave: $('pySave'),
  toastArea: $('toastArea'), confirmBackdrop: $('confirmBackdrop'), confirmIcon: $('confirmIcon'),
  confirmTitle: $('confirmTitle'), confirmText: $('confirmText'), confirmOk: $('confirmOk'), confirmCancel: $('confirmCancel'),
};

const TOOL_ICONS = {
  'git-ref-manager': 'git-branch', 'agents-cfg-manager': 'package', 'key-manager': 'key',
  'build-runner': 'wrench', 'code-flow': 'network', 'hlk-viewer': 'file-text', 'script-editor': 'file-code',
  'token-meter': 'gauge', 'kvm-scope': 'monitor'
};
// 說明網站與各工具的頁面（docs/ 的檔名）
const DOCS_URL = 'https://tpe28601.github.io/Dev-Toolbox/';
const DOC_PAGES = {
  'git-ref-manager': 'git-ref-manager', 'agents-cfg-manager': 'cfg-manager', 'key-manager': 'key-manager',
  'build-runner': 'build-runner', 'code-flow': 'code-flow', 'hlk-viewer': 'hlk-viewer', 'script-editor': 'script-editor',
  'kvm-scope': 'kvm-scope/',
};
const HUB_ISSUE_URL = 'https://github.com/tpe28601/Dev-Toolbox/issues/new';
const ACCENT_NAMES = { blue: '藍', green: '綠', violet: '紫', orange: '橘', rose: '玫瑰' };
const BG_NAMES = { graphite: '石墨', warm: '暖灰', nord: '冷灰藍', contrast: '高對比', black: '純黑', plain: '經典',
  liquid: '液態玻璃', glass: '霧面玻璃', frost: '磨砂', metal: '金屬', pearl: '珠光', glow: '光暈', grid: '網格', dots: '點陣', dusk: '暮色', forest: '森林', mono: '黑白', cyber: '霓虹' };

const params = new URLSearchParams(location.search);
const state = {
  tools: [],
  // 預設首頁是總覽；?tool= 直達工具頁、?page=settings 直達設定頁（舊書籤 URL 仍有效）
  page: ['settings', 'manage', 'kit'].includes(params.get('page')) ? params.get('page')
    : (params.get('tool') && params.get('page') !== 'dash') ? 'tool' : 'dash',
  selected: params.get('tool') || load('hub.selected') || null,
  busy: {},          // id -> 'start' | 'stop'
  lastError: {},     // id -> 啟動失敗（只給沒有回傳 startError 的舊伺服器用）
  activity: null,    // /api/activity 最近的工作（總覽頁輪詢）
  activityError: false,   // 這一次讀不到：不能當成「沒有工作、沒有失敗」
  dashFp: '',        // 總覽卡片的渲染指紋：資料沒變就不重建（避免 5 秒輪詢打斷懸浮按鈕）
  failCount: 0,      // 連續連線失敗次數；偶發一次不顯示錯誤
  pollTimer: null,
  hubClosed: false,
  settings: { pythonPath: '' },
  hub: null,         // /api/health 回傳（版本／port/uptime），供總覽摘要列
  hubAt: 0,          // 取得 state.hub 的時間（performance.now），讓 uptime 在兩次輪詢之間逐秒前進
  loaded: false,     // 第一次 /api/tools 成功前為 false：總覽顯示「讀取中…」而不是 0 / 0
  uptimeTimer: null,
  setTab: params.get('tab') || load('hub.setTab') || 'look',   // 設定頁左側選單目前的分類
  kitTab: 'demo',
};

function load(k) { try { return localStorage.getItem(k); } catch (_) { return null; } }
function save(k, v) { try { localStorage.setItem(k, v); } catch (_) { /* 只影響記憶 */ } }
function icon(name, opts) {
  if (window.HubIcons) return HubIcons.svg(name, opts || {});
  return window.TbIcons ? TbIcons.svg(name, opts || {}) : '';
}
function el(tag, cls, text) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text != null) e.textContent = text;
  return e;
}

// ---------- 基礎 API ----------
// 介面檔案更新了、但 Hub 伺服器還是舊程式時，新的 API 會回 404：改成說明要重新啟動 Hub
const RESTART_MSG = 'Hub 需要重新啟動才能使用這個功能（請關閉 Hub 後重新開啟）。';
function restartError() {
  const err = new Error(RESTART_MSG);
  err.code = 'HUB_RESTART';
  return err;
}
async function apiPost(path, body) {
  const resp = await fetch(path, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Toolbox-Request': '1' },
    body: JSON.stringify(body || {}),
  });
  if (resp.status === 404 && path.startsWith('/api/')) throw restartError();
  let data = null;
  try { data = await resp.json(); } catch (_) { /* 非 JSON 回應 */ }
  if (!data || data.ok !== true) {
    const msg = (data && data.error && data.error.message) || `HTTP ${resp.status}`;
    const err = new Error(msg);
    err.code = data && data.error ? data.error.code : 'HTTP_ERROR';
    throw err;
  }
  return data;
}

async function apiGet(path) {
  const resp = await fetch(path);
  if (resp.status === 404 && path.startsWith('/api/')) throw restartError();
  if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
  return resp.json();
}

// ---------- 通知與確認 ----------
const TOAST_ICONS = { ok: 'circle-check', danger: 'triangle-alert', warn: 'triangle-alert', info: 'info' };
function toast(kind, text, ms = 4200) {
  const t = el('div', `tb-toast tb-toast--${kind}`);
  t.innerHTML = icon(TOAST_ICONS[kind] || 'info');
  t.appendChild(el('span', '', text));
  els.toastArea.appendChild(t);
  setTimeout(() => t.remove(), ms);
}

// 版本說明（GitHub Release 內文）轉成安全的 DOM：只支援標題、項目符號、編號、段落、
// **粗體**、`程式碼`、[文字](網址) 與裸網址；全部用 textContent 建節點，不用 innerHTML，不會被注入。
function mdInline(parent, text) {
  const re = /(\*\*([^*]+)\*\*)|(`([^`]+)`)|(\[([^\]]+)\]\((https?:\/\/[^\s)]+)\))|(https?:\/\/[^\s<>()]+)/g;
  let last = 0, m;
  while ((m = re.exec(text))) {
    if (m.index > last) parent.append(document.createTextNode(text.slice(last, m.index)));
    if (m[2]) parent.append(el('strong', '', m[2]));
    else if (m[4]) parent.append(el('code', '', m[4]));
    else {
      const url = m[7] || m[8];
      const a = el('a', '', m[6] || url);
      a.href = url; a.target = '_blank'; a.rel = 'noopener noreferrer';
      parent.append(a);
    }
    last = re.lastIndex;
  }
  if (last < text.length) parent.append(document.createTextNode(text.slice(last)));
}
function mdRender(target, md) {
  target.replaceChildren();
  let list = null, para = null;
  const flush = () => { list = null; para = null; };
  for (const raw of String(md || '').replace(/\r/g, '').split('\n')) {
    const line = raw.trimEnd();
    let m;
    if (!line.trim()) { flush(); continue; }
    if ((m = line.match(/^\s*#{1,6}\s+(.*)$/))) { flush(); const h = el('div', 'hub-md__h'); mdInline(h, m[1]); target.append(h); continue; }
    if ((m = line.match(/^\s*[-*+]\s+(.*)$/)) || (m = line.match(/^\s*\d+[.)]\s+(.*)$/))) {
      const ordered = /^\s*\d/.test(line);
      if (!list || list.tagName !== (ordered ? 'OL' : 'UL')) { para = null; list = el(ordered ? 'ol' : 'ul'); target.append(list); }
      const li = el('li'); mdInline(li, m[1]); list.append(li); continue;
    }
    list = null;
    if (!para) { para = el('p'); target.append(para); } else para.append(document.createTextNode(' '));
    mdInline(para, line.trim());
  }
}

function confirmDialog(title, text, options = {}) {
  if (!els.confirmBackdrop.classList.contains('tb-hidden') || installProgress.open) return Promise.resolve(false);
  return new Promise((resolve) => {
    const opener = document.activeElement; // 關閉後把焦點還回去
    // 標題圖示依情境上色：warn（停止、關閉）／danger（刪除、重設）／info（安裝等一般確認）
    const tone = options.tone || (options.danger ? 'danger' : options.icon ? 'info' : 'warn');
    els.confirmBackdrop.firstElementChild.dataset.tone = tone;
    els.confirmIcon.innerHTML = icon(options.icon || (tone === 'info' ? 'info' : 'triangle-alert'), { size: 22, anim: 'pop' });
    els.confirmTitle.textContent = title;
    els.confirmText.textContent = text;
    const notes = $('confirmNotes');
    notes.classList.toggle('tb-hidden', !options.notes);
    if (options.notes) mdRender(notes, options.notes); else notes.replaceChildren();
    const link = $('confirmLink');
    const linkOk = options.link && /^https:\/\/github\.com\//.test(options.link.url || '');
    link.classList.toggle('tb-hidden', !linkOk);
    link.onclick = linkOk ? () => window.open(options.link.url, '_blank', 'noopener,noreferrer') : null;
    els.confirmOk.textContent = options.label || '確定';
    els.confirmOk.classList.toggle('tb-btn--danger', tone !== 'info' || !options.label);
    els.confirmOk.classList.toggle('tb-btn--primary', tone === 'info' && Boolean(options.label));
    els.confirmBackdrop.classList.remove('tb-hidden');
    els.confirmCancel.focus();
    const done = (val) => {
      els.confirmBackdrop.classList.add('tb-hidden');
      if (opener && typeof opener.focus === 'function' && document.contains(opener)) opener.focus();
      els.confirmOk.removeEventListener('click', okFn);
      els.confirmCancel.removeEventListener('click', cancelFn);
      els.confirmBackdrop.removeEventListener('click', backFn);
      document.removeEventListener('keydown', keyFn, true);
      resolve(val);
    };
    const okFn = () => done(true);
    const cancelFn = () => done(false);
    const backFn = (ev) => { if (ev.target === els.confirmBackdrop) done(false); };
    const keyFn = (ev) => {
      if (ev.key === 'Escape') { done(false); return; }
      if (ev.key === 'Tab') { // Tab 只在對話框看得到的按鈕之間循環
        ev.preventDefault();
        const btns = [$('confirmLink'), els.confirmCancel, els.confirmOk].filter((b) => !b.classList.contains('tb-hidden'));
        const i = btns.indexOf(document.activeElement);
        btns[(i + (ev.shiftKey ? btns.length - 1 : 1)) % btns.length].focus();
      }
    };
    els.confirmOk.addEventListener('click', okFn);
    els.confirmCancel.addEventListener('click', cancelFn);
    els.confirmBackdrop.addEventListener('click', backFn);
    document.addEventListener('keydown', keyFn, true);
  });
}

// ---------- 狀態判定 ----------
function visibleTools() { return state.tools.filter((t) => t.installed && !t.hidden); }
function toolById(id) { return visibleTools().find((t) => t.id === id) || null; }
function toolIcon(t) {
  return /^[a-z0-9][a-z0-9-]{0,39}$/.test(t.icon || '') ? t.icon
    : TOOL_ICONS[t.id] || (t.source === 'link' ? 'external-link' : 'square');
}
// 工具／連結的圖示：自訂（圖示名稱、emoji、上傳圖片）優先，否則用預設圖示
function toolIconHtml(t, opts = {}) {
  const c = t && t.customIcon;
  const size = opts.size || 16;
  if (c && c.kind === 'image' && /^\/api\/icon\?id=[a-z0-9-]+&v=\d+$/.test(c.value)) {
    return `<img class="hub-custom-icon" src="${c.value}" width="${size}" height="${size}" alt="" draggable="false">`;
  }
  if (c && c.kind === 'emoji' && c.value) {
    const s = el('span', 'hub-emoji-icon', c.value);
    s.style.fontSize = Math.round(size * 0.95) + 'px';
    s.setAttribute('aria-hidden', 'true');
    return s.outerHTML;
  }
  if (c && c.kind === 'name' && /^[a-z0-9][a-z0-9-]{0,39}$/.test(c.value)) return icon(c.value, opts);
  return icon(toolIcon(t), opts);
}

function toolState(t) {
  // 更新的下載期間工具還在執行，照常可以用；開始替換檔案才算處理中
  if (state.busy[t.id] && !(state.busy[t.id] === 'update' && t.running && !installLocked(t.id))) return 'busy';
  if (!t.installed) return 'missing';
  if (t.running) return 'running';
  return 'stopped';
}
// 預設 port 上的程式沒有回應：可能是在 Hub 外啟動的這個工具，不能當成沒有在執行
const unsure = (t) => Boolean(t.unanswered) && toolState(t) === 'stopped';
const unsureText = (t) => `port ${t.port} 上的程式沒有回應，無法確認 ${t.name} 是不是還在執行。確認之前不能更新、解除安裝或清除資料。`;
// 有新版（已檢查過、版本相符）：側欄黃點、總覽「更新」鈕與指標
function updateOffer(t) {
  const c = t && updateChecks.get(t.id);
  return c && !c.pending && c.offer && c.current === t.version ? c.offer : null;
}
// 總覽／側欄只在還沒檢查過時查一次（伺服器有一小時快取）；過期重查交給工具頁與管理工具頁
function peekUpdates() {
  for (const t of visibleTools()) if (t.canUpdate && t.installed && !updateChecks.has(t.id)) ensureUpdateCheck(t);
  // Hub 沒有別的頁面會常開著查，所以過期就重查；已經查到新版就不用，提示才不會閃
  const hub = hubUpdateTarget();
  if (hub && !updateOffer(hub)) ensureUpdateCheck(hub);
}
// 上次啟動失敗：Hub 會記住，重新整理頁面後還在；下次啟動時清掉
function startError(t) {
  if (toolState(t) !== 'stopped') return null;
  return (t.startError === undefined ? state.lastError[t.id] : t.startError) || null;
}
// 錯誤訊息常是一整段程式輸出：取看得懂的一句，完整內容在啟動記錄
function shortReason(message) {
  const m = /^\S+ 啟動即結束（exit (-?\d+)）([\s\S]*)$/.exec(message);
  if (!m) return message;
  // 去掉 Python 的 ^^^^ 標記，以及 PowerShell 的位置資訊
  const lines = m[2].split(' / ').map((s) => s.trim()).filter((s) => s && !/^(\^|~|\+|File "|At .+:\d+|位於 .+:\d+)/.test(s));
  const last = lines.pop() || '';
  const missing = /^ModuleNotFoundError: No module named '([^']+)'/.exec(last);
  if (missing) return `缺少 Python 套件 ${missing[1]}`;
  // 是完整的錯誤訊息才顯示；只剩程式碼片段時改寫結束代碼
  return /^[\w.]*(Error|Exception)\b/.test(last) || /[\u4e00-\u9fff]/.test(last) ? last : `啟動後馬上結束（結束代碼 ${m[1]}）`;
}
function clockText(ms) { return new Date(ms).toLocaleString('zh-TW', { month: 'numeric', day: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false }); }
// 側欄要特別標出來的狀況：[色調, 圖示, 文字]。形狀不同，不只靠顏色分辨
function navMark(t) {
  if (t.url) return null;
  const s = toolState(t);
  if (s === 'missing') return ['danger', 'circle-x', '未安裝'];
  if (unsure(t)) return ['warn', 'circle-help', '無法確認'];
  if (startError(t)) return ['danger', 'circle-x', '啟動失敗'];
  if (s === 'stopped' && t.crash) return ['danger', 'circle-x', '意外結束'];
  return updateOffer(t) && s !== 'busy' ? ['warn', 'download', `有新版 v${updateOffer(t).version}`] : null;
}
const BADGE = {
  busy: ['tb-badge tb-badge--accent', '處理中'], running: ['tb-badge tb-badge--ok', '執行中'],
  missing: ['tb-badge tb-badge--danger', '未安裝'], stopped: ['tb-badge', '未啟動'],
};
// 狀態標籤 [class, 文字]：總覽的卡片和工具頁共用
function statusBadge(t) {
  const s = toolState(t);
  if (s === 'busy') return [BADGE.busy[0], busyLabel(state.busy[t.id])];
  if (unsure(t)) return ['tb-badge tb-badge--warn', '無法確認'];
  if (startError(t)) return ['tb-badge tb-badge--danger', '啟動失敗'];
  if (s === 'stopped' && t.crash) return ['tb-badge tb-badge--danger', '意外結束'];
  return BADGE[s];
}
function stateLabel(t) {
  if (t.source === 'link') return '網站連結';
  const s = toolState(t);
  if (s === 'busy') return busyLabel(state.busy[t.id]);
  if (s === 'missing') return t.error || '未安裝';
  if (s === 'running') {
    const r = t.running;
    return `v${t.version} · 127.0.0.1:${r.port} · pid ${r.pid}${r.managed ? '' : '（外部啟動）'}`;
  }
  if (unsure(t)) return `v${t.version} · 無法確認是不是在執行`;
  return t.web ? `v${t.version}` : `v${t.version} · 只有 CLI`;
}

function busyLabel(action) {
  return { start: '啟動中…', stop: '停止中…', update: '下載並安裝中…', install: '安裝中…' }[action];
}

// ---------- 工具 iframe（keep-alive） ----------
// 每個看過的工具一個 panel＋iframe：切頁只 hide/show，不重建、不重新載入，
// 工具頁面狀態（表單、進行中的工作面板等）完整保留；工具停止或 port 變更才銷毀。
const frames = new Map();   // id -> { panel, frame, url, origin }

// 風格（ui-kit 4.0 data-style）。classic＝0.5.x 外觀，配色另由 hub.bg（17 種）決定。
const LOOKS = {
  lite: ['液態玻璃・輕量', '半透明面板與高光邊，不吃效能'],
  liquid: ['液態玻璃', '完整毛玻璃與光暈，較吃顯示卡'],
  flat: ['簡潔扁平', '白底細線，最安靜'],
  pro: ['深色專業', '密度高、直角，底部有狀態列'],
  soft: ['柔光', '新擬物，浮起與凹陷的陰影'],
  aurora: ['極光', '漸層細框與柔和背景'],
  brutal: ['粗框', '粗黑框、實色陰影'],
  term: ['終端機', '等寬字、直角，綠色系'],
  paper: ['紙本', '米色底、襯線標題'],
  neon: ['霓虹', '深底與發光邊'],
  tonal: ['色塊', '大圓角、整塊色調'],
  classic: ['經典', '0.5.x 的外觀，可再選 17 種配色'],
};
// 嵌入的工具若還是 ui-kit 3.x（看不懂 style），改送最接近的舊配色（bg）
const LOOK_BG = { lite: 'glass', liquid: 'liquid', flat: 'plain', pro: 'graphite', soft: 'pearl', aurora: 'glow',
  brutal: 'contrast', term: 'black', paper: 'warm', neon: 'cyber', tonal: 'nord' };
function savedBg() { const v = load('hub.bg'); return BG_NAMES[v] ? v : 'graphite'; }
function hubStyle() {
  const look = TbTheme.get().style;
  return look === 'classic' ? savedBg() : (LOOK_BG[look] || 'plain');
}
// Hub 自己：只有經典風格才掛舊配色（data-hub-bg），其他風格交給 ui-kit 4.0
function applyHubBg() {
  const root = document.documentElement;
  const bg = TbTheme.get().style === 'classic' ? savedBg() : 'plain';
  if (bg === 'plain') delete root.dataset.hubBg; else root.dataset.hubBg = bg;
}

function themeMessage() {
  const { mode, accent, style } = TbTheme.get();
  return { type: 'tb-theme', mode, accent, style, bg: hubStyle() };
}
function sendFrameTheme(rec) {
  rec.frame.contentWindow?.postMessage(themeMessage(), rec.origin);
}

function createFrame(t) {
  const panel = el('div', 'hub-frame-panel tb-hidden');
  const frame = el('iframe');
  frame.title = t.name || '工具畫面';
  frame.setAttribute('referrerpolicy', 'no-referrer');
  frame.setAttribute('allow', 'fullscreen; clipboard-write');   // 全螢幕（例如 Code Flow）、複製圖片到剪貼簿（例如 KVM Scope 截圖）
  const origin = new URL(t.running.url).origin;
  const rec = { panel, frame, url: t.running.url, origin, loaded: false, timer: 0 };
  frame.addEventListener('load', () => {
    rec.loaded = true;
    clearTimeout(rec.timer);
    sendFrameTheme(rec);
  });
  panel.appendChild(frame);
  // 載入失敗時的說明卡（嵌入被工具拒絕、或太久沒有回應）
  const fail = el('div', 'hub-frame-fail tb-hidden');
  panel.appendChild(fail);
  rec.fail = fail;
  els.frameBox.appendChild(panel);
  frames.set(t.id, rec);
  loadFrame(t, rec);
  return rec;
}

function showFrameFail(t, rec, title, reason) {
  const card = el('div', 'tb-card hub-frame-fail__card');
  const head = el('div', 'tb-card__head');
  const ic = el('span', 'tb-card__icon');
  ic.innerHTML = icon('triangle-alert', { size: 20 });
  const txt = el('div');
  txt.append(el('h2', 'tb-card__title', title), el('div', 'tb-muted tb-small', reason));
  head.append(ic, txt);
  const acts = el('div', 'tb-row');
  const pop = el('button', 'tb-btn tb-btn--primary');
  pop.type = 'button';
  pop.innerHTML = icon('external-link', { anim: 'nudge' }) + '在新視窗開啟';
  pop.addEventListener('click', () => window.open(rec.url, '_blank', 'noopener'));
  const again = el('button', 'tb-btn');
  again.type = 'button';
  again.innerHTML = icon('refresh-cw', { anim: 'spin' }) + '重新載入';
  again.addEventListener('click', () => loadFrame(t, rec));
  acts.append(pop, again);
  card.append(head, acts);
  rec.fail.replaceChildren(card);
  rec.fail.classList.remove('tb-hidden');
  rec.frame.classList.add('tb-hidden');
}

// 先問 Hub 工具允不允許被嵌入（不允許時瀏覽器只會顯示禁止圖示），再載入；
// 10 秒內沒有載入完成也顯示說明卡。
async function loadFrame(t, rec) {
  rec.fail.classList.add('tb-hidden');
  rec.frame.classList.remove('tb-hidden');
  rec.loaded = false;
  clearTimeout(rec.timer);
  try {
    const r = await apiPost('/api/tools/embed-check', { id: t.id });
    if (!r.embeddable) { showFrameFail(t, rec, '這個工具不能嵌在 Hub 裡顯示', r.reason); return; }
  } catch (_) { /* 檢查失敗就直接載入 */ }
  rec.timer = setTimeout(() => {
    if (!rec.loaded) showFrameFail(t, rec, '工具畫面沒有回應', '10 秒內沒有載入完成。可以在新視窗開啟，或重新載入一次。');
  }, 10000);
  const query = new URLSearchParams(TbTheme.query());
  query.set('embedded', '1');
  query.set('bg', hubStyle());
  query.set('hubOrigin', location.origin);
  rec.frame.src = `${rec.url}/?${query}`;
}

function destroyFrame(id) {
  const rec = frames.get(id);
  if (!rec) return;
  if (keyLock === rec) releaseKeyLock();
  rec.panel.remove();   // 移出 DOM 即卸載 iframe
  frames.delete(id);
}

// 每次重新render：工具已停止或 port 變更的 frame 立即銷毀（下次顯示時重建）
function syncFrames() {
  for (const [id, rec] of frames) {
    const t = toolById(id);
    if (!t || !t.running || t.running.url !== rec.url) destroyFrame(id);
  }
}

// 鍵盤鎖定：瀏覽器只准最外層的頁面鎖定鍵盤（Esc、Win 等），內嵌的工具要請 Hub 代為鎖定。
// 工具送 { type:'toolbox:keyboard-lock', on }，Hub 回 { type:'toolbox:keyboard-locked', ok }。
// 只在那個工具的畫面正在全螢幕時有效；離開全螢幕、換成別的畫面全螢幕、工具畫面移除時就解除。
let keyLock = null;   // 目前要求鎖定的 frame 記錄
function releaseKeyLock() {
  keyLock = null;
  navigator.keyboard?.unlock?.();
}
window.addEventListener('message', async (ev) => {
  if (!ev.data || ev.data.type !== 'toolbox:keyboard-lock') return;
  const rec = [...frames.values()].find((r) => r.frame.contentWindow === ev.source && r.origin === ev.origin);
  if (!rec) return;
  if (ev.data.on !== true) { if (keyLock === rec) releaseKeyLock(); return; }
  let ok = false;
  if (navigator.keyboard?.lock && document.fullscreenElement === rec.frame) {
    keyLock = rec;
    try { await navigator.keyboard.lock(); ok = keyLock === rec; } catch (_) { /* 瀏覽器不准：回報失敗 */ }
    if (!ok && keyLock === rec) keyLock = null;
    if (!keyLock) navigator.keyboard.unlock();   // 等待期間已經離開全螢幕
  }
  rec.frame.contentWindow?.postMessage({ type: 'toolbox:keyboard-locked', ok }, rec.origin);
});
document.addEventListener('fullscreenchange', () => {
  if (keyLock && document.fullscreenElement !== keyLock.frame) releaseKeyLock();
});

// 工具畫面裡按 Ctrl+K：按鍵只會送到工具，由工具的 tb-theme.js 送 { type:'toolbox:palette' } 請 Hub 開指令面板。
// 全螢幕時面板會被蓋住，不開。
window.addEventListener('message', (ev) => {
  if (!ev.data || ev.data.type !== 'toolbox:palette' || document.fullscreenElement) return;
  const rec = [...frames.values()].find((r) => r.frame.contentWindow === ev.source && r.origin === ev.origin);
  if (!rec || document.querySelector('dialog[open]') || !els.confirmBackdrop.classList.contains('tb-hidden')) return;
  openPalette();
  // 沒選東西就關掉時，焦點還給工具，可以接著打字
  $('palette').addEventListener('close', () => { if (document.activeElement === document.body) rec.frame.focus(); }, { once: true });
});

// 主題變更：广播給所有 frame（含隱藏中的，切回來時也是正確主題）
function postThemeToFrames() {
  for (const rec of frames.values()) sendFrameTheme(rec);
  if (kitFrame) kitFrame.contentWindow?.postMessage(themeMessage(), location.origin);
}

function showFrame(t) {
  for (const rec of frames.values()) rec.panel.classList.add('tb-hidden');
  if (!t || !t.running) return;
  (frames.get(t.id) || createFrame(t)).panel.classList.remove('tb-hidden');
}

// ---------- 畫面 ----------
function renderNav() {
  els.nav.innerHTML = '';
  for (const t of visibleTools()) {
    const s = toolState(t), mark = navMark(t);
    const status = [s === 'running' ? '執行中' : s === 'busy' ? busyLabel(state.busy[t.id]) : '', mark ? mark[2] : ''].filter(Boolean).join('，');
    const a = el('a', 'tb-nav__item hub-nav__tool');
    a.href = `?tool=${encodeURIComponent(t.id)}`;
    if (state.page === 'tool' && t.id === state.selected) a.setAttribute('aria-current', 'page');
    a.title = [...new Set([t.name, status, stateLabel(t)])].filter(Boolean).join('｜');
    a.setAttribute('aria-label', status ? `${t.name}，${status}` : t.name);
    a.innerHTML = toolIconHtml(t, { anim: 'pop' });
    a.appendChild(el('span', 'tb-nav__label', t.name));
    // 圓點只表示執行中（外部啟動為空心）或處理中；未啟動不放
    if (s === 'running' || s === 'busy') {
      const dot = el('span', `tb-dot tb-dot--${s === 'busy' ? 'busy' : 'ok'} hub-nav__dot${s === 'running' && !t.running.managed ? ' hub-dot--external' : ''}`);
      dot.setAttribute('aria-hidden', 'true');
      a.appendChild(dot);
    }
    if (mark) {
      const m = el('span', `hub-nav__mark hub-nav__mark--${mark[0]}`);
      m.setAttribute('aria-hidden', 'true');
      m.innerHTML = icon(mark[1], { size: 15 });
      a.appendChild(m);
    }
    a.addEventListener('click', (ev) => { ev.preventDefault(); if (t.url) openLink(t); else select(t.id); });
    els.nav.appendChild(a);
  }
  if (state.page === 'dash') els.navDash.setAttribute('aria-current', 'page');
  else els.navDash.removeAttribute('aria-current');
  if (state.page === 'settings') els.navSettings.setAttribute('aria-current', 'page');
  else els.navSettings.removeAttribute('aria-current');
  if (state.page === 'manage') $('navManage').setAttribute('aria-current', 'page');
  else $('navManage').removeAttribute('aria-current');
  // 元件範例平常不放側欄（設定 › 進階可打開）；從 Ctrl+K 進到那頁時暫時顯示，才看得出目前在哪
  $('navKit').classList.toggle('tb-hidden', state.settings?.showKit !== true && state.page !== 'kit');
  if (state.page === 'kit') $('navKit').setAttribute('aria-current', 'page');
  else $('navKit').removeAttribute('aria-current');
  // 窄版頂部列會橫向捲動：換頁時把目前的項目捲進畫面（輪詢重畫時不動，避免畫面跳）
  const cur = state.page + ':' + (state.page === 'tool' ? state.selected : '') + ':' + els.nav.children.length;
  if (cur !== renderNav.last) {
    renderNav.last = cur;
    const item = els.side.querySelector('[aria-current="page"]');
    if (item && els.side.scrollWidth > els.side.clientWidth) item.scrollIntoView({ block: 'nearest', inline: 'center' });   // center：靠邊會被淡出遮住
  }
}

function kv(rows) {
  els.phMeta.innerHTML = '';
  for (const [k, v] of rows) {
    const dd = el('dd');
    dd.appendChild(el('code', '', v));
    els.phMeta.append(el('dt', '', k), dd);
  }
}

function renderPlaceholder(title, desc, iconName, hint) {
  els.frameBox.classList.add('tb-hidden');
  els.placeholder.classList.remove('tb-hidden');
  els.phIcon.innerHTML = String(iconName).startsWith('<') ? iconName : icon(iconName, { size: 20 });
  els.phTitle.textContent = title;
  els.phDesc.textContent = desc || '';
  els.phHint.textContent = hint || '';
  els.phCallout.classList.toggle('tb-hidden', !hint);
}

function renderTool() {
  const t = state.selected ? toolById(state.selected) : null;
  els.toolIcon.classList.toggle('tb-hidden', !t);
  const brandIcon = t ? toolIconHtml(t, { size: 17 }) : '';
  if (els.toolIcon.innerHTML !== brandIcon) els.toolIcon.innerHTML = brandIcon;
  renderUpdateButton(els.toolUpdate, t?.canUpdate ? t : null);
  if (!t) {
    els.toolName.textContent = 'Dev-Toolbox';
    els.toolBadge.className = 'tb-hidden';
    els.toolStatus.textContent = '';
    [els.btnStart, els.btnStop, els.btnReload, els.btnPopout].forEach((b) => b.classList.add('tb-hidden'));
    els.toolNote.classList.add('tb-hidden');
    els.phMeta.innerHTML = '';
    els.phStart.classList.add('tb-hidden');
    $('phLog').classList.add('tb-hidden');
    els.phCallout.classList.remove('tb-callout--warn', 'tb-callout--danger');
    renderPlaceholder('請選擇工具', '從側邊欄開啟工具，或到「管理工具」新增。', 'layout-dashboard', '');
    showFrame(null);
    return;
  }
  const s = toolState(t);
  els.toolName.textContent = t.name;
  els.toolStatus.textContent = stateLabel(t).replace('（外部啟動）', '');   // 外部啟動另有標籤與說明

  const canStart = s === 'stopped' && (t.web || t.cli) && t.installed;
  // 未啟動：只顯示「啟動」；執行中：停止（外部啟動的不能停，不顯示）、重新載入、新視窗；
  // 啟動中／停止中：保留對應按鈕顯示轉圈。用不到的按鈕直接隱藏，不顯示成灰色。
  const busy = state.busy[t.id];
  const external = s === 'running' && !t.running.managed;
  els.btnStart.classList.toggle('tb-hidden', busy !== 'start');   // 未啟動時的入口是卡片上的「啟動這個工具」
  els.btnStart.disabled = !canStart;
  els.btnStart.classList.toggle('is-busy', busy === 'start');
  els.btnStop.classList.toggle('tb-hidden', !(s === 'running' || busy === 'stop'));
  els.btnStop.disabled = s !== 'running' || Boolean(busy);
  els.btnStop.classList.toggle('is-busy', busy === 'stop');
  els.btnReload.classList.toggle('tb-hidden', s !== 'running');
  els.btnPopout.classList.toggle('tb-hidden', s !== 'running');
  els.toolNote.classList.add('tb-hidden');
  els.btnStop.title = external ? '外部啟動的工具：Hub 會先請它自己關閉' : '';
  const [badge, badgeText] = statusBadge(t);
  els.toolBadge.className = badge;
  els.toolBadge.textContent = external ? '外部啟動' : badgeText;

  if (s === 'running') {
    els.placeholder.classList.add('tb-hidden');
    els.frameBox.classList.remove('tb-hidden');
    showFrame(t);
    return;
  }
  showFrame(null);
  const rows = [['版本', t.version || '?'], ['執行環境', t.runtime || '?']];
  if (t.web) rows.push(['預設 port', `${t.port}（被占用時自動換）`]);
  kv(rows);
  let hint = '';
  if (!t.installed) hint = `${t.error || '未安裝'}。請執行 Setup.bat。`;
  else if (!t.web && t.cli) hint = '開啟後會在新的終端機視窗執行。';
  else if (unsure(t)) hint = unsureText(t);
  else if (startError(t)) hint = `${clockText(startError(t).time)} 啟動失敗：${shortReason(startError(t).message)}`;
  else if (t.crash) hint = crashText(t);
  renderPlaceholder(t.name, t.desc || '', toolIconHtml(t, { size: 20 }), hint);
  els.phCallout.classList.toggle('tb-callout--warn', unsure(t));
  els.phCallout.classList.toggle('tb-callout--danger', !unsure(t) && Boolean(startError(t) || t.crash));
  els.phStart.classList.toggle('tb-hidden', !(t.web || t.cli) || !t.installed);
  els.phStart.disabled = !canStart;
  els.phStart.classList.toggle('is-busy', state.busy[t.id] === 'start');
  $('phLog').classList.toggle('tb-hidden', !(startError(t) ? startError(t).log : t.crash) || !hasFeature('tool-log'));
}

// ---------- 工具意外結束與啟動記錄 ----------
function crashText(t) {
  return `${clockText(t.crash.time)} 意外結束（結束代碼 ${t.crash.code}）`;
}
const logDialog = $('logDialog');
async function showToolLog(t) {
  $('logTitle').textContent = `${t.name}：啟動記錄`;
  $('logSub').textContent = '讀取中…';
  $('logText').textContent = '';
  if (!logDialog.open) logDialog.showModal();
  try {
    const r = await apiGet(`/api/tools/log?id=${encodeURIComponent(t.id)}`);
    $('logSub').textContent = r.startedAt ? `${new Date(r.startedAt).toLocaleString('zh-TW', { hour12: false })} 啟動${t.crash ? `，${crashText(t)}` : ''}` : '還沒有從 Hub 啟動過。';
    $('logText').textContent = [r.errors.trim() && `── 錯誤輸出 ──\n${r.errors.trim()}`, r.output.trim() && `── 一般輸出 ──\n${r.output.trim()}`]
      .filter(Boolean).join('\n\n') || (r.startedAt ? '這次執行沒有任何輸出。' : '');
    $('logText').scrollTop = 0;
  } catch (err) { $('logSub').textContent = `讀取失敗：${err.message}`; }
}
$('logClose').addEventListener('click', () => logDialog.close());
logDialog.addEventListener('click', (ev) => { if (ev.target === logDialog) logDialog.close(); });
$('logCopy').addEventListener('click', async () => {
  try { await navigator.clipboard.writeText($('logText').textContent); toast('ok', '已複製記錄'); }
  catch (_) { toast('danger', '無法複製，請選取文字後按 Ctrl+C'); }
});
$('phLog').addEventListener('click', () => { const t = toolById(state.selected); if (t) showToolLog(t); });

// ---------- 進行中的工作（/api/tools 每個工具的 jobs；null＝這個工具不會回報） ----------
function toolJobs(t) { return (t && t.jobs) || []; }
function jobElapsed(job) {
  if (!job.startedAt) return '';
  const min = Math.floor((Date.now() - job.startedAt) / 60000);
  return min < 1 ? '不到 1 分鐘' : min < 60 ? `已 ${min} 分鐘` : `已 ${Math.floor(min / 60)} 小時 ${min % 60} 分`;
}
// 確認視窗用：會回報的工具列出實際的工作，不會回報的只能提醒
// 查不到工具的工作狀態：stale＝顯示的是舊資料，unknown＝一直查不到；剛開始查不到（retry）先不提示
function jobsStale(t) {
  const s = t && t.jobsInfo && t.jobsInfo.status;
  if (s === 'unknown') return '查不到工作狀態';
  if (s !== 'stale') return '';
  return `工作狀態已過期（最後更新 ${new Date(t.jobsInfo.at).toLocaleTimeString('zh-TW', { hour: '2-digit', minute: '2-digit', hour12: false })}）`;
}
// 停止、更新、關閉前先請 Hub 立刻重查一次進行中的工作；查不到就用手上的資料
let askingJobs = false;
async function freshTools() {
  if (!hasFeature('jobs-refresh') || !state.tools.some((t) => t.running && t.jobs)) return;
  askingJobs = true;
  try { state.tools = (await apiPost('/api/tools/jobs/refresh', {})).tools || state.tools; }
  catch (_) { for (const t of state.tools) if (t.jobsInfo) t.jobsInfo.status = 'unknown'; }
  finally { askingJobs = false; }
}
function interruptNote(tools) {
  const lines = tools.flatMap((t) => toolJobs(t).map((j) => `${t.name}：${j.title}${j.state === 'queued' ? '（排隊中）' : ''}`));
  const unknown = tools.filter((t) => !t.jobs).map((t) => t.name);
  const unsure = tools.filter((t) => t.jobs && t.jobsInfo && t.jobsInfo.status !== 'ok').map((t) => t.name);
  return [
    lines.length ? `正在進行的工作可能會被中斷：\n${lines.join('\n')}` : '',
    unknown.length ? `${unknown.join('、')} 如果有進行中的工作，會被中斷。` : '',
    unsure.length ? `查不到 ${unsure.join('、')} 目前的工作狀態，可能還有工作在進行。` : '',
    !lines.length && !unknown.length && !unsure.length ? '目前沒有進行中的工作。' : '',
  ].filter(Boolean).join('\n');
}

// 更新時一起送出：確認視窗列過的工作可以中斷；確認之後才開始的，Hub 會停下來不更新
function confirmedJobs(t) {
  return { jobs: toolJobs(t).map((j) => String(j.id)), jobsUnknown: Boolean(t.jobs && t.jobsInfo && t.jobsInfo.status !== 'ok') };
}

function hubRestartNote() {
  const stops = state.tools.filter((t) => t.running && t.running.managed && !t.running.keep);
  return stops.length ? `Hub 會重新啟動，並停止 ${stops.map((t) => t.name).join('、')}。\n${interruptNote(stops)}` : 'Hub 會重新啟動。';
}

// ---------- 總覽（dashboard） ----------
function fmtUptime(sec) {
  sec = Math.max(0, Math.floor(+sec || 0));
  const h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60);
  return h ? `${h} 小時 ${m} 分` : (m ? `${m} 分 ${sec % 60} 秒` : `${sec} 秒`);
}

// 摘要列：uptime 以最後一次 /api/health 的值加上本機經過時間推算，每秒更新
function renderDashSummary() {
  if (state.hubClosed) return;
  if (state.failCount > 1) { els.dashSummary.textContent = '連不上 Hub，以下是中斷前的資料'; return; }
  if (!state.loaded) { els.dashSummary.textContent = '讀取中…'; return; }
  const tools = visibleTools().filter((t) => !t.url);
  const run = tools.filter((t) => t.running).length;
  const parts = [`${run} / ${tools.length} 個工具執行中`];
  if (state.hub) {
    const sec = (+state.hub.uptimeSec || 0) + (performance.now() - state.hubAt) / 1000;
    parts.push(`Hub 已運行 ${fmtUptime(sec)}`);
  }
  els.dashSummary.textContent = parts.join('　·　');
}

// 工具卡與網站連結卡共用的標題列：圖示、名稱與一行說明、右邊的狀態
function cardHead(t, sub, subTone, end) {
  const top = el('div', 'hub-tool-card__top');
  const ic = el('span', 'tb-card__icon');
  ic.innerHTML = toolIconHtml(t, { anim: 'pop' });
  const text = el('div', 'hub-tool-card__text');
  text.append(el('div', 'hub-tool-card__name', t.name),
    el('div', 'tb-muted tb-small hub-tool-card__sub' + (subTone ? ` hub-tool-card__sub--${subTone}` : ''), sub));
  top.append(ic, text, end);
  return top;
}

function renderDash() {
  if (state.hubClosed) {
    els.pageDash.classList.add('is-closed');
    els.dashSummary.textContent = 'Hub 已關閉，可以關閉這個頁面。';
    return;
  }
  renderDashSummary();
  if (!state.loaded) return;   // 清單還沒回來：保留「讀取中…」，不畫空卡片

  // 卡片是整組重建的：資料（含 busy／activity）沒變就不重建，
  // 否則 5 秒輪詢會重置過渡動畫，也容易打斷正在懸浮操作按鈕的滑鼠。
  peekUpdates();
  const offers = visibleTools().map((t) => (updateOffer(t) ? t.id + '@' + updateOffer(t).version : '')).join(',');
  const hub = hubUpdateTarget(), hubCheck = hub && updateChecks.get(hub.id);
  if (hubCheck && !hubCheck.pending) hubChecked = true;
  const checks = [updateOffer(hub)?.version, hubChecked, updateErrors()];
  const elapsed = visibleTools().flatMap((t) => toolJobs(t).map(jobElapsed));
  const fp = JSON.stringify([state.tools, state.busy, state.activity, state.activityError, offers, checks, elapsed, installNow && installLocked(installNow.toolId)]);
  if (fp === state.dashFp) return;
  state.dashFp = fp;
  renderMetrics();
  renderHubNotice();

  els.dashGrid.innerHTML = '';
  const linksBox = $('dashLinks');
  linksBox.innerHTML = '';
  $('dashEmpty').classList.toggle('tb-hidden', visibleTools().length > 0);
  const links = visibleTools().filter((t) => t.url);
  $('dashLinksHead').classList.toggle('tb-hidden', !links.length);
  for (const t of links) linksBox.appendChild(linkCard(t));
  for (const t of visibleTools()) {
    if (t.url) continue;
    const s = toolState(t);
    const busy = state.busy[t.id];
    const card = el('article', 'tb-card tb-card--interactive hub-tool-card');
    if (s !== 'missing') card.tabIndex = 0;
    card.setAttribute('data-tool', t.id);

    const fail = startError(t), crashed = s === 'stopped' && !fail && t.crash;
    const [tone, label] = statusBadge(t);
    let stateText = label, sub = t.desc || '', subTone = '';
    if (s === 'missing') sub = t.error || sub;
    else if (s === 'running') {
      const jobs = toolJobs(t).length;
      if (jobs) stateText = `${jobs} 個工作進行中`;
      sub = `127.0.0.1:${t.running.port} · v${t.version}${t.running.managed ? '' : ' · 外部啟動'}`;
      if (jobsStale(t)) { sub = jobsStale(t); subTone = 'warn'; }
    } else if (unsure(t)) {
      sub = `port ${t.port} 上的程式沒有回應`; subTone = 'warn';
    } else if (fail) {
      sub = `${clockText(fail.time)} ${shortReason(fail.message)}`; subTone = 'danger';
    } else if (crashed) {
      sub = crashText(t); subTone = 'danger';
    }
    if (subTone === 'danger') card.classList.add('is-failed');
    const version = [t.runtimeDetail, t.version ? `v${t.version}` : ''].filter(Boolean).join(' · ');
    const top = cardHead(t, sub || version, subTone, el('span', tone, stateText));
    // 卡片上只放一行，其餘放在提示
    top.querySelector('.hub-tool-card__sub').title = [...new Set([sub, t.desc, version])].filter(Boolean).join('\n');
    card.appendChild(top);

    // 操作鈕常駐（0.6.0）：未啟動→啟動；執行中→開啟、停止、新視窗；有新版→更新。規則與工具頁相同。
    const acts = el('div', 'hub-tool-card__acts');
    const btn = (cls, label, iconName, anim, onClick, title) => {
      const b = el('button', 'tb-btn tb-btn--sm' + (cls ? ' ' + cls : ''));
      b.type = 'button';
      b.innerHTML = icon(iconName, { anim }) + (label ? `<span>${label}</span>` : '');
      if (title) { b.title = title; b.setAttribute('aria-label', title); }
      b.addEventListener('click', (ev) => { ev.stopPropagation(); onClick(); });
      acts.appendChild(b);
      return b;
    };
    if (t.installed && (t.web || t.cli)) {
      if (s === 'stopped' || busy === 'start') {
        const sb = btn('', fail ? '重試' : '啟動', fail ? 'refresh-cw' : 'play', 'nudge', () => startTool(t.id));
        sb.disabled = s !== 'stopped';
        sb.classList.toggle('is-busy', busy === 'start');
      }
      if (s === 'running') btn('tb-btn--primary', '開啟', 'chevron-right', 'nudge', () => select(t.id));
      if (s === 'running' || busy === 'stop') {
        const pb = btn('tb-btn--danger', '停止', 'square', 'pop', () => stopTool(t.id),
          (t.running && !t.running.managed) ? '停止（外部啟動的工具）' : '');
        pb.disabled = s !== 'running';
        pb.classList.toggle('is-busy', busy === 'stop');
      }
      if (s === 'stopped' && (fail ? fail.log : crashed) && hasFeature('tool-log')) btn('', '查看記錄', 'file-text', 'pop', () => showToolLog(t));
      const offer = updateOffer(t);
      if (offer && (s === 'stopped' || s === 'running' || busy === 'update')) {
        const ub = btn('hub-btn-update', busy === 'update' ? '更新中…' : `更新 v${offer.version}`, 'download', 'bounce', () => applyUpdate(t));
        ub.disabled = Boolean(busy) || unsure(t);
        if (unsure(t)) ub.title = unsureText(t);
        ub.classList.toggle('is-busy', busy === 'update');
      }
      if (s === 'running' && t.web) {
        btn('tb-btn--icon tb-btn--ghost hub-tool-card__pop', '', 'external-link', 'nudge',
          () => window.open(t.running.url, '_blank', 'noopener'), '在新視窗開啟');
      }
    }
    card.appendChild(acts);

    if (s !== 'missing') {
      card.addEventListener('click', () => select(t.id));
      card.addEventListener('keydown', (ev) => { if (ev.key === 'Enter' && ev.target === card) select(t.id); });
    }
    els.dashGrid.appendChild(card);
  }
  renderActivity();
}

// 網站連結卡：與工具卡同版型（圖示、名稱、網域），整張可點、開新分頁
function linkCard(t) {
  const card = el('article', 'tb-card tb-card--interactive hub-tool-card hub-link-card');
  card.tabIndex = 0;
  card.setAttribute('role', 'link');
  const mark = el('span', 'hub-link-card__mark');
  mark.innerHTML = icon('external-link', { size: 14, anim: 'nudge' });
  mark.title = '在新分頁開啟';
  let host = '';
  try { host = new URL(t.url).host.replace(/^www\./, ''); } catch (_) { host = t.url; }
  card.append(cardHead(t, [host, t.desc].filter(Boolean).join(' · '), '', mark));
  card.title = t.url;
  card.addEventListener('click', () => openLink(t));
  card.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') openLink(t); });
  return card;
}

// ---------- 最近的工作（/api/activity：Hub 讀各工具 history.jsonl 聚合）----------
function fmtAgo(ms) {
  const d = Date.now() - ms;
  if (d < 60e3) return '剛剛';
  if (d < 3600e3) return `${Math.floor(d / 60e3)} 分鐘前`;
  if (d < 86400e3) return `${Math.floor(d / 3600e3)} 小時前`;
  if (d < 7 * 86400e3) return `${Math.floor(d / 86400e3)} 天前`;
  return new Date(ms).toLocaleDateString('zh-TW', { month: 'numeric', day: 'numeric' }) + ' 日';
}

const ACT_ICON = { ok: 'circle-check', warn: 'triangle-alert', fail: 'circle-x' };
const ACT_BADGE = {
  warn: ['tb-badge tb-badge--warn', '成功但有略過'],
  fail: ['tb-badge tb-badge--danger', '失敗'],
  stopped: ['tb-badge', '已取消'],
};

function dayLabel(ms) {
  const d = new Date(ms), today = new Date();
  const start = new Date(today.getFullYear(), today.getMonth(), today.getDate()).getTime();
  if (ms >= start) return '今天';
  if (ms >= start - 86400e3) return '昨天';
  return `${d.getMonth() + 1} 月 ${d.getDate()} 日`;
}
function todayStart() { const n = new Date(); return new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime(); }
const TL_TONE = { ok: 'ok', warn: 'warn', fail: 'danger' };

// 「最近的工作」上方：會回報工作的工具，各自最近一次的結果（伺服器回傳 tools；舊伺服器沒有就不顯示）
const ACT_LAST = { ok: ['ok', '成功'], warn: ['warn', '成功但有略過'], fail: ['danger', '失敗'], stopped: ['', '已取消'] };
function renderActTools() {
  const sources = (state.activity && state.activity.tools) || [];
  const box = $('dashActTools');
  box.classList.toggle('tb-hidden', !sources.length);
  $('dashActNote').classList.toggle('tb-hidden', !sources.length);
  if (!sources.length) return;
  const infos = sources.map((s) => ({ ...s, tool: state.tools.find((t) => t.id === s.id) })).filter((s) => s.tool);
  box.replaceChildren(...infos.map(({ id, last, tool }) => {
    const usable = Boolean(toolById(id));
    const card = el(usable ? 'button' : 'div', 'tb-card hub-act-tool' + (usable ? ' tb-card--interactive' : ''));
    if (usable) { card.type = 'button'; card.title = `開啟 ${tool.name}`; card.addEventListener('click', () => select(id)); }
    const glyph = el('span', 'tb-card__icon');
    glyph.innerHTML = toolIconHtml(tool);
    glyph.setAttribute('aria-hidden', 'true');
    const [tone, label] = last ? (ACT_LAST[last.status] || ['', '']) : ['', tool.installed ? '還沒有記錄' : '尚未安裝'];
    const head = el('span', 'hub-act-tool__head');
    head.append(el('strong', '', tool.name), el('span', 'tb-badge' + (tone ? ` tb-badge--${tone}` : ''), label));
    const text = el('span', 'hub-act-tool__text');
    text.append(head, el('span', 'tb-muted tb-small hub-act-tool__last', last ? `${last.title} · ${fmtAgo(last.time)}` : '做完工作後會顯示最近一次的結果'));
    if (last) text.title = [last.title, last.detail].filter(Boolean).join('\n');
    card.append(glyph, text);
    return card;
  }));
  const others = state.tools.filter((t) => DOC_PAGES[t.id] && !sources.some((s) => s.id === t.id)).map((t) => t.name);
  $('dashActNote').textContent = others.length ? `沒有工作記錄可以顯示：${others.join('、')}` : '';
}

// 時間軸預設只列最新 5 筆，「顯示更多」一次多 10 筆；展開的筆數在輪詢重畫後保留，重新載入才還原
const ACT_FIRST = 5, ACT_STEP = 10;
let actShown = ACT_FIRST;
$('dashActMore').addEventListener('click', () => { actShown += ACT_STEP; renderActivity(); });
$('dashActLess').addEventListener('click', () => {
  actShown = ACT_FIRST;
  renderActivity();
  $('dashActMore').focus({ preventScroll: true });
  $('dashActsHead').scrollIntoView({ block: 'nearest' });
});

function renderActivity() {
  if (!els.dashActs) return;
  els.dashActs.innerHTML = '';
  renderActTools();
  const all = (state.activity && state.activity.result) || [];
  const items = all.slice(0, actShown);
  const hidden = all.length - items.length;
  $('dashActMore').classList.toggle('tb-hidden', !hidden);
  $('dashActMoreText').textContent = `顯示更多（還有 ${hidden} 筆）`;
  $('dashActLess').classList.toggle('tb-hidden', items.length <= ACT_FIRST);
  renderRunningJobs();
  if (!items.length) {
    if (!els.dashActs.children.length) els.dashActs.appendChild(el('li', 'tb-muted tb-small hub-timeline__empty', state.activityError ? '讀不到工作記錄，Hub 會繼續重試。' : !state.activity ? '讀取中…' : '目前沒有工作記錄；工具執行過工作後會顯示在這裡。'));
    return;
  }
  let group = '';
  for (const a of items) {
    const g = a.time ? dayLabel(a.time) : '';
    if (g !== group) { group = g; els.dashActs.appendChild(el('li', 'tb-timeline__group', g || '時間不明')); }
    const li = el('li', `tb-timeline__item tb-timeline__item--${TL_TONE[a.status] || 'accent'} hub-tl`);
    const tm = a.time ? new Date(a.time).toLocaleTimeString('zh-TW', { hour: '2-digit', minute: '2-digit', hour12: false }) : '';
    li.appendChild(el('span', 'tb-timeline__time', tm));
    li.appendChild(el('span', 'tb-timeline__dot'));
    const body = el('div', 'hub-tl__body');
    const ttl = el('div', 'tb-timeline__title');
    ttl.appendChild(document.createTextNode(a.title || ''));
    const bd = ACT_BADGE[a.status];
    if (bd) ttl.appendChild(el('span', bd[0] + ' hub-tl__badge', bd[1]));
    body.appendChild(ttl);
    const src = toolById(a.tool);
    body.appendChild(el('div', 'tb-timeline__sub', [src ? src.name : '', a.detail].filter(Boolean).join(' · ') || '—'));
    li.appendChild(body);
    if (src) {
      li.tabIndex = 0;
      li.setAttribute('role', 'link');
      li.title = `開啟 ${src.name}` + (a.time ? `（${fmtAgo(a.time)}）` : '');
      li.addEventListener('click', () => select(a.tool));
      li.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') select(a.tool); });
    }
    els.dashActs.appendChild(li);
  }
}

// 時間軸最上面：進行中的工作
function renderRunningJobs() {
  const rows = visibleTools().flatMap((t) => toolJobs(t).map((job) => ({ t, job })))
    .sort((a, b) => (a.job.state === 'queued') - (b.job.state === 'queued'));   // 排隊中的放後面
  if (!rows.length) return;
  els.dashActs.appendChild(el('li', 'tb-timeline__group', '進行中'));
  for (const { t, job } of rows) {
    const li = el('li', 'tb-timeline__item tb-timeline__item--accent hub-tl');
    const time = job.startedAt ? new Date(job.startedAt).toLocaleTimeString('zh-TW', { hour: '2-digit', minute: '2-digit', hour12: false }) : '';
    const body = el('div', 'hub-tl__body');
    const title = el('div', 'tb-timeline__title', job.title);
    title.appendChild(el('span', 'tb-badge tb-badge--accent hub-tl__badge', job.state === 'queued' ? '排隊中' : job.percent >= 0 ? `${job.percent}%` : '進行中'));
    if (jobsStale(t)) title.appendChild(el('span', 'tb-badge tb-badge--warn hub-tl__badge', '資料已過期'));
    body.append(title, el('div', 'tb-timeline__sub', [t.name, job.detail, jobElapsed(job), jobsStale(t)].filter(Boolean).join(' · ')));
    li.append(el('span', 'tb-timeline__time', time), el('span', 'tb-timeline__dot'), body);
    li.tabIndex = 0;
    li.setAttribute('role', 'link');
    li.title = `開啟 ${t.name}`;
    li.addEventListener('click', () => select(t.id));
    li.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') select(t.id); });
    els.dashActs.appendChild(li);
  }
}

let hubChecked = false;   // Hub 查過一次以後，背景重查時不再顯示「檢查中」
// 查不到新版的數量（工具＋Hub）：有的話不能說「都是最新版」
function updateErrors() {
  return [hubUpdateTarget(), ...visibleTools().filter((t) => t.canUpdate && t.installed)]
    .filter((t) => t && updateChecks.get(t.id)?.status === 'error').length;
}
function openHubUpdate() {
  state.page = 'settings';
  setSettingsTab('about');
  renderAll();
}
// Hub 自己有新版：總覽最上面提示，帶到設定 › 關於
function renderHubNotice() {
  const offer = updateOffer(hubUpdateTarget());
  $('hubNotice').classList.toggle('tb-hidden', !offer);
  if (offer) $('hubNoticeText').textContent = `Hub 有新版 v${offer.version}，目前是 v${state.hub.version}。`;
}
$('hubNoticeOpen').addEventListener('click', openHubUpdate);

// 總覽上方 4 個指標：執行中工具、可更新、今天的工作、今天失敗（資料來自 /api/tools、更新檢查、/api/activity）
function renderMetrics() {
  const box = $('dashMetrics');
  if (!box) return;
  const tools = visibleTools().filter((t) => !t.url);
  const run = tools.filter((t) => t.running);
  const ext = run.filter((t) => !t.running.managed).length;
  const upd = tools.filter((t) => updateOffer(t));
  const hub = hubUpdateTarget(), hubOffer = updateOffer(hub);
  const pending = (hub && !hubChecked) || tools.some((t) => t.canUpdate && updateChecks.get(t.id)?.pending);
  const newer = [...(hubOffer ? [`Hub v${hubOffer.version}`] : []), ...upd.map((t) => `${t.name} v${updateOffer(t).version}`)];
  const errors = updateErrors();
  const acts = ((state.activity && state.activity.result) || []).filter((a) => a.time >= todayStart());
  // 今天的數字由 Hub 算（清單只有最近 40 筆，工作多時會少算）；舊伺服器沒有就用清單算
  const today = state.activity?.today || { total: acts.length, fail: acts.filter((a) => a.status === 'fail').length, warn: acts.filter((a) => a.status === 'warn').length };
  const { total, fail: fails, warn: warns, stopped = 0 } = today;
  const metric = (tone, label, value, sub, onClick, title) => {
    const m = el(onClick ? 'button' : 'div', 'tb-metric' + (tone ? ` tb-metric--${tone}` : ''));
    if (onClick) { m.type = 'button'; m.addEventListener('click', onClick); }
    if (title) m.title = title;
    m.append(el('span', 'tb-metric__label', label), el('span', 'tb-metric__value', String(value)));
    if (sub) m.appendChild(el('span', 'tb-metric__sub', sub));
    return m;
  };
  box.replaceChildren(
    metric(run.length ? 'ok' : '', '執行中的工具', `${run.length} / ${tools.length}`,
      run.length ? run.map((t) => t.name).join('、') + (ext ? `（${ext} 個外部啟動）` : '') : (tools.some(unsure) ? `${tools.filter(unsure).length} 個無法確認` : '都沒有在執行')),
    metric(newer.length ? 'warn' : '', '可以更新', pending && !newer.length ? '…' : newer.length,
      newer.length ? newer.join('、') : pending ? '檢查中' : errors ? `${errors} 個查不到新版` : '都是最新版',
      upd.length ? () => { state.page = 'manage'; setUrl(); renderAll(); } : hubOffer ? openHubUpdate : null,
      upd.length ? '到管理工具更新' : hubOffer ? '到設定 › 關於更新 Hub' : ''),
    ...(!state.activity && !state.activityError ? [
      metric('', '今天的工作', '…', '讀取中'),
      metric('', '今天失敗', '…', '讀取中'),
    ] : state.activityError ? [
      metric('warn', '今天的工作', '—', '讀不到工作記錄'),
      metric('warn', '今天失敗', '—', '讀不到，不代表沒有失敗'),
    ] : [
      metric('', '今天的工作', total, total ? `${total - fails - warns - stopped} 成功${warns ? ` · ${warns} 有略過` : ''}${stopped ? ` · ${stopped} 已取消` : ''}` : '今天還沒有工作'),
      metric(fails ? 'danger' : '', '今天失敗', fails, fails ? '看下方「最近的工作」' : '沒有失敗'),
    ]),
  );
}

function renderAll() {
  syncFrames();   // 先清掉已停止／port 變更的 frame，再決定畫面
  els.pageTool.classList.toggle('tb-hidden', state.page !== 'tool');
  els.pageSettings.classList.toggle('tb-hidden', state.page !== 'settings');
  els.pageDash.classList.toggle('tb-hidden', state.page !== 'dash');
  $('pageManage').classList.toggle('tb-hidden', state.page !== 'manage');
  $('pageKit').classList.toggle('tb-hidden', state.page !== 'kit');
  renderNav();
  renderStatusBar();
  if (state.page === 'tool') renderTool();
  if (state.page === 'settings') { renderUpdateButton(els.hubUpdate, hubUpdateTarget()); renderHubStatus(); }
  if (state.page === 'dash') renderDash();
  if (state.page === 'manage') renderLibrary();
  if (state.page === 'kit') renderKit();
}

// ---------- 導覽 ----------
function setUrl() {
  const q = state.page !== 'tool' ? `?page=${state.page}${state.page === 'settings' ? `&tab=${state.setTab}` : ''}`
    : (state.selected ? `?tool=${encodeURIComponent(state.selected)}` : location.pathname);
  history.replaceState(null, '', q);
}

function openDash() {
  state.page = 'dash';
  setUrl();
  renderAll();
}

function select(id) {
  state.page = 'tool';
  state.selected = id;
  save('hub.selected', id);
  setUrl();
  renderAll();
}

function openSettings(tab) {
  state.page = 'settings';
  if (tab) setSettingsTab(tab);
  setUrl();
  renderAll();
  showSettingsTab();
  loadPython();
}
function openPage(page) {
  if (page === 'settings') { openSettings(); return; }
  state.page = page;
  setUrl();
  renderAll();
}

// ---------- Hub 與工具操作 ----------
// 連不上 Hub：每一頁上方都顯示提示，畫面留著最後一次的資料；輪詢會繼續，連上就自動消失
function showOffline(on) {
  $('offlineBar').classList.toggle('tb-hidden', !on);
}
async function refresh() {
  if (state.hubClosed || $('libraryDialog').open) return;
  try {
    const data = await apiGet('/api/tools?page=1');
    if (state.hubClosed || $('libraryDialog').open) return;
    state.tools = data.tools || [];
    state.loaded = true;
    if (data.focus && toolById(data.focus)) select(data.focus);   // 點了通知
    if (!state.selected || !toolById(state.selected)) {
      state.selected = visibleTools().find((t) => !t.url)?.id || null;
      if (state.page === 'tool') setUrl();
    }
    if (state.page === 'dash') {   // 總覽頁多取 uptime 與「最近的工作」（各一個請求，失敗各自降級）
      const [hb, act] = await Promise.allSettled([apiGet('/api/health'), apiGet('/api/activity?limit=40')]);
      if (state.hubClosed) return;
      state.hub = hb.status === 'fulfilled' ? hb.value : null;
      state.hubAt = performance.now();
      state.activity = act.status === 'fulfilled' ? act.value : null;
      state.activityError = act.status !== 'fulfilled';
    }
    state.failCount = 0;
    showOffline(false);
    renderHubCard();
    renderAll();
  } catch (err) {
    if (state.hubClosed) return;
    state.failCount += 1;
    if (state.failCount === 1) { setTimeout(refresh, 800); return; }  // 先安靜重試一次
    showOffline(true);
    renderHubCard();
  }
}

// Hub 關閉後一起關掉頁面。瀏覽器只准關閉沒有上一頁記錄的視窗（在工具裡切過頁就不行）；
// 被擋下時，獨立視窗把標題改成「Hub 已關閉 [代碼]」，由通知區圖示（Hub-Tray.ps1）找到並關閉。
// 一般分頁不改標題，避免整個瀏覽器視窗被關掉，留著「Hub 已關閉」的說明。
// 獨立視窗由 Hub-Window.ps1 帶 window=app 開啟；切頁會改網址，所以記在這個視窗的 sessionStorage
const inAppWindow = (() => {
  try {
    if (params.get('window') === 'app') sessionStorage.setItem('hub.window', 'app');
    return sessionStorage.getItem('hub.window') === 'app';
  } catch (_) { return false; }
})();
function closeHubWindow() {
  setTimeout(() => {
    window.close();
    if (inAppWindow) document.title = `Hub 已關閉 [${crypto.randomUUID()}]`;
  }, 600);
}

async function shutdownHub() {
  if (state.shuttingDown || askingJobs) return;
  await freshTools();
  const own = state.tools.filter((t) => t.running && t.running.managed);
  const stays = own.filter((t) => t.running.keep).map((t) => t.name);
  const stops = own.filter((t) => !t.running.keep);
  const details = ['確定要關閉 Dev-Toolbox Hub？',
    stops.length ? `會一起停止：${stops.map((t) => t.name).join('、')}。\n${interruptNote(stops)}` : '',
    stays.length ? `會繼續執行：${stays.join('、')}。` : ''].filter(Boolean).join('\n\n');
  const ok = await confirmDialog('關閉 HUB', details, { label: '關閉 HUB', tone: 'warn' });
  if (!ok) return;
  state.shuttingDown = true;
  try {
    await apiPost('/api/shutdown');
  } catch (err) {
    state.shuttingDown = false;
    toast('danger', `關閉 Hub 失敗：${err.message}`, 7000);
    return;
  }
  state.hubClosed = true;
  showOffline(false);
  clearInterval(state.pollTimer);
  clearInterval(state.uptimeTimer);
  state.tools = [];
  els.dashRefresh.disabled = true;
  els.navSettings.classList.add('tb-hidden');
  ['navKit', 'navSearch', 'hubCard'].forEach((id) => $(id).classList.add('tb-hidden'));
  if ($('palette').open) $('palette').close();
  openDash();
  toast('ok', 'Hub 已關閉');
  closeHubWindow();
}

async function startTool(id) {
  if (!id || state.busy[id]) return;
  state.busy[id] = 'start';
  delete state.lastError[id];
  renderAll();
  try {
    const r = await apiPost('/api/tools/start', { id });
    toast('ok', r.result.opened ? '已開啟工具' : `已啟動（port ${r.result.port}）`);
  } catch (err) {
    state.lastError[id] = { time: Date.now(), message: err.message, log: true };
    toast('danger', `${toolById(id)?.name || id} 啟動失敗：${shortReason(err.message)}`, 7000);
  } finally {
    delete state.busy[id];
    await refresh();
  }
}

async function stopTool(id) {
  if (!id || state.busy[id] || askingJobs) return;
  await freshTools();
  const t = toolById(id) || {};
  if (!t.running) { await refresh(); return; }   // 重查時發現已經結束
  const external = t.running && !t.running.managed;
  const ok = await confirmDialog(external ? '停止外部啟動的工具' : '停止工具', external
    ? `「${t.name}」是外部啟動的工具（不是由 Hub 開的）。Hub 會先請它自己關閉；沒有回應時，確認在聽 port ${t.running.port} 的行程確實是這個工具，才結束它的行程（pid ${t.running.pid}）。\n\n${interruptNote([t])}`
    : `確定要停止「${t.name}」？\n\n${interruptNote([t])}`, { label: '停止', tone: 'warn' });
  if (!ok) return;
  state.busy[id] = 'stop';
  renderAll();
  try {
    await apiPost('/api/tools/stop', { id });
    toast('ok', '已停止');
  } catch (err) {
    toast('danger', `停止失敗：${err.message}`, 7000);
  } finally {
    delete state.busy[id];
    await refresh();
  }
}

const updateChecks = new Map();

function hubUpdateTarget() {
  return state.hub?.version ? { id: 'dev-toolbox', name: 'Dev-Toolbox Hub', version: state.hub.version } : null;
}

// 設定 → 更新卡片的「Hub 版本」列：目前版本、從哪裡執行、檢查狀態；「檢查更新」略過快取重查
// 執行位置：說明列後面的短句，詳細說明放滑鼠提示
const RUN_FROM = {
  git: ['從 git 資料夾執行，可用 git pull 更新', '用「下載更新」取得的新版會放在 Hub 的更新資料夾，不會改動 repo。'],
  store: ['從 Hub 更新資料夾執行', ''],
  folder: ['從安裝資料夾執行', ''],
};
function renderHubStatus() {
  const target = hubUpdateTarget();
  const check = target && updateChecks.get(target.id);
  const runFrom = (state.hub && state.hub.runFrom) || (check && check.runFrom) || '';
  $('hubVerText').textContent = target ? `v${target.version}` : '';
  const where = RUN_FROM[runFrom];
  const localUpdates = state.hub?.updateStorage === 'local';
  $('hubRunFrom').textContent = where ? ` · ${where[0]}${localUpdates ? ' · 更新暫存於本機帳號' : ''}` : '';
  $('hubRunFrom').title = localUpdates
    ? '更新目前使用 LocalAppData。更新完成後可從原位置重開 Hub，或確認安裝資料夾可寫入。'
    : (where ? where[1] : '');
  const status = $('hubUpdateStatus');
  let text = '檢查中…', tone = 'muted', title = '';
  const oldServer = state.hub && !(Array.isArray(state.hub.features) && state.hub.features.includes('hub-update-status'));
  if (!target) { text = '讀取中…'; }
  // 舊伺服器（0.5.1 以前）的檢查結果不可信（陣列沒展開，永遠查不到新版），直接請使用者重開
  // 狀態是右側按鈕旁的小標籤：文字精簡（版本已在標題），完整說明放在滑鼠提示
  else if (oldServer) { text = '需要重新啟動 Hub'; tone = 'warn'; title = RESTART_MSG; }
  else if (check && !check.pending) {
    if (check.restart) { text = '需要重新啟動 Hub'; tone = 'warn'; title = RESTART_MSG; }
    else if (check.status === 'error') { text = '無法連到 GitHub'; tone = 'warn'; title = (check.message || '') + '（離線或被擋，稍後會再試）'; }
    else if (check.offer) { text = `有新版 v${check.offer.version}`; tone = 'accent'; }
    else { text = '已是最新'; tone = 'ok'; title = `目前 v${target.version} 已是 GitHub 上的最新版`; }
  }
  status.innerHTML = tone === 'ok' ? icon('check', { size: 12 }) : tone === 'warn' ? icon('triangle-alert', { size: 12 }) : '';
  status.append(document.createTextNode(text));
  status.title = title;
  status.className = 'tb-badge hub-update-status' + ({ ok: ' tb-badge--ok', warn: ' tb-badge--warn', accent: ' tb-badge--accent' }[tone] || '');
  $('hubCheck').disabled = !target || Boolean(check && check.pending) || Boolean(state.busy[target && target.id]);
}
$('hubCheck').addEventListener('click', () => {
  const target = hubUpdateTarget();
  if (!target || state.busy[target.id]) return;
  updateChecks.set(target.id, { current: '', force: true });   // current 不符 → renderUpdateButton 立刻重查
  renderAll();
});

// 管理工具 →「檢查更新」：已安裝的官方工具全部立即重查（平常一小時查一次）
$('checkTools').addEventListener('click', async () => {
  const tools = state.tools.filter((t) => t.installed && t.canUpdate && !state.busy[t.id]);
  if (!tools.length) { toast('info', '沒有已安裝的官方工具。'); return; }
  const button = $('checkTools');
  button.disabled = true;
  button.classList.add('is-busy');
  try {
    for (const t of tools) updateChecks.set(t.id, { current: '', force: true });   // current 不符 → 立刻重查
    releaseLists.clear();   // 更新說明也跟著重讀（伺服器剛查過，不會多查）
    const checks = tools.map((t) => ensureUpdateCheck(t));
    await Promise.all(checks.map((c) => c.done));
    const failed = checks.filter((c) => c.status === 'error');
    const held = tools.filter((t) => t.held).length;
    const found = checks.filter((c) => c.offer).length;
    if (failed.length) toast('warn', `${failed.length} 個工具查不到：${failed[0].message || '無法連到 GitHub'}`, 7000);
    else toast('ok', found ? `有 ${found} 個工具可以更新。` : held ? `沒有要更新的工具（${held} 個停在選定的版本）。` : '都是最新版。');
  } finally {
    button.disabled = false;
    button.classList.remove('is-busy');
  }
});

const installProgress = $('installProgress');
installProgress.addEventListener('cancel', (event) => event.preventDefault());

function packageDetails(update) {
  if (!update.size) return '';
  const size = update.size < 1048576
    ? Math.ceil(update.size / 1024) + ' KB' : (update.size / 1048576).toFixed(1) + ' MB';
  return [update.variant === 'lite' ? '輕量版' : update.variant === 'portable' ? '內附 Python' : '', size]
    .filter(Boolean).join(' · ');
}

// 安裝／更新進度：下載有百分比與已下載大小；驗證、安裝階段用不定進度條。
const INSTALL_STAGES = { download: '下載中', verify: '驗證檔案中', install: '安裝中（解壓並切換版本）', done: '完成' };
function fmtMB(n) { return (Number(n || 0) / 1048576).toFixed(1); }
// 工具的安裝與更新顯示在每一頁上方的長條，Hub 照常能用；只有更新 Hub 自己用視窗（之後會換成新的頁面）
let installNow = null;   // 進行中的工作（Hub 回傳的 job）
let installName = '';
function installLocked(id) { return Boolean(installNow && installNow.toolId === id && installNow.state === 'running' && !installNow.canCancel && !installNow.cancelling); }
// 一次只裝一個：已經有安裝在進行時先說明，不要等使用者確認完才失敗
function installBusy() {
  const running = updateQueue && updateQueue.running;
  if (!installName && !running) return false;
  toast('info', `正在安裝${running ? '清單裡的工具' : `「${installName}」`}，請等它完成或先取消。`);
  return true;
}
function installStep(job) {
  if (job && job.cancelling) return ['取消中', ''];
  const stage = job ? job.stage : 'download';
  if (stage === 'download' && job && job.total > 0) {
    const pct = Math.min(100, Math.floor(job.received * 100 / job.total));
    return ['下載中', `${pct}% · ${fmtMB(job.received)} / ${fmtMB(job.total)} MB`, pct];
  }
  if (stage === 'install') return job.canCancel ? ['解壓中', ''] : ['安裝中', '正在替換檔案，這一步不能取消，請不要關閉 Hub。'];
  return [INSTALL_STAGES[stage] || '處理中', ''];
}
// 長條：單一安裝，或「全部更新」「安裝多個」的整份清單
function renderInstallBar() {
  const q = updateQueue && updateQueue.running ? updateQueue : null;
  $('installBar').classList.toggle('tb-hidden', !q && !installName);
  if (!q && !installName) return;
  let title = installName, [step, detail, pct] = installStep(installNow);
  if (q) {
    const at = q.rows.findIndex((r) => ['wait', 'check', 'run'].includes(r.state));
    const row = q.rows[Math.max(0, at)];
    title = `${row.name}（${Math.max(0, at) + 1} / ${q.rows.length}）`;
    if (row.state !== 'run' || !installNow || installNow.toolId !== row.id) [step, detail, pct] = ['準備中', ''];
    if (q.cancelling) [step, detail, pct] = [installNow && installLocked(row.id) ? '裝完這一個就停止' : '取消中', ''];
  }
  $('installBarName').textContent = title;
  $('installBarStep').textContent = [step, detail].filter(Boolean).join(' · ');
  const wrap = $('installBarFill').parentElement;
  wrap.classList.toggle('tb-progress--indeterminate', pct === undefined);
  $('installBarFill').style.width = pct === undefined ? '' : pct + '%';
  if (pct === undefined) wrap.removeAttribute('aria-valuenow'); else wrap.setAttribute('aria-valuenow', String(pct));
  $('installBarList').classList.toggle('tb-hidden', !q);
  const cancel = $('installBarCancel');
  cancel.classList.toggle('tb-hidden', !hasFeature('install-cancel'));
  cancel.disabled = q ? Boolean(q.cancelling) : !(installNow && installNow.canCancel);
  cancel.title = cancel.disabled && !(q || installNow || {}).cancelling ? '正在替換檔案，這一步不能取消' : '';
}
async function cancelInstall() {
  const work = updateQueue && updateQueue.running ? updateQueue.id : installNow && installNow.id;
  if (!work) return;
  $('installBarCancel').disabled = $('installCancel').disabled = true;
  try { await apiPost('/api/tools/update/cancel', { work }); }
  catch (err) { toast('warn', err.message); }
}
$('installBarCancel').addEventListener('click', cancelInstall);
$('installCancel').addEventListener('click', cancelInstall);
$('installBarList').addEventListener('click', () => openUpdateAll());
// 失敗或取消後的訊息
function installFailed(name, verb, err) {
  if (err.canceled) toast('info', `已取消${verb} ${name}，${verb === '安裝' ? '沒有安裝任何檔案' : '版本沒有變'}。`);
  else toast('danger', `${name} ${verb}失敗：${err.message}`, 7000);
}
function renderInstallProgress(job) {
  const locked = installNow && !installNow.canCancel;
  installNow = job;
  if (job && Boolean(locked) !== !job.canCancel) renderAll();   // 開始替換檔案：工具畫面換成「安裝中」
  renderInstallBar();
  if (!installProgress.open) return;

  const stage = job ? job.stage : 'download';
  const bar = $('installProgressBar');
  const wrap = bar.parentElement;
  const known = stage === 'download' && job && job.total > 0;
  const pct = known ? Math.min(100, Math.floor(job.received * 100 / job.total)) : 0;
  wrap.classList.toggle('tb-progress--indeterminate', !known);
  bar.style.width = known ? pct + '%' : '';
  wrap.setAttribute('aria-valuenow', known ? String(pct) : '');
  $('installCancel').classList.toggle('tb-hidden', !hasFeature('install-cancel'));
  $('installCancel').disabled = !(job && job.canCancel);
  const status = $('installProgressStatus');
  status.innerHTML = icon('loader');
  status.append(document.createTextNode(job && job.cancelling ? '取消中' : INSTALL_STAGES[stage] || '處理中'));
  $('installProgressDetail').textContent = known
    ? `${pct}% · ${fmtMB(job.received)} / ${fmtMB(job.total)} MB`
    : stage === 'install' ? '需要幾秒鐘，請不要關閉 Hub。' : '';
}
async function downloadAndInstall(name, request) {
  openInstallProgress(name, null, request.id === 'dev-toolbox');
  try {
    // Let the browser paint the progress dialog before starting the request.
    await new Promise((resolve) => requestAnimationFrame(() => setTimeout(resolve, 0)));
    return { result: await followInstall((await apiPost('/api/tools/update/apply', request)).job) };
  } finally {
    closeInstallProgress();
  }
}
function openInstallProgress(name, job, isHub) {
  installNow = null;
  if (isHub) {
    $('installProgressTitle').textContent = name;
    installProgress.showModal();
  } else installName = name;
  renderInstallProgress(job);
}
function closeInstallProgress() {
  installNow = null;
  installName = '';
  installProgress.close();
  renderInstallBar();
}
// 安裝在 Hub 背景進行，這裡只負責顯示進度；偶爾一次查不到不算失敗
async function followInstall(job) {
  for (let missed = 0; ;) {
    renderInstallProgress(job);
    if (job.state === 'done') return job.result;
    if (job.state === 'canceled') throw Object.assign(new Error('已取消'), { canceled: true });
    if (job.state === 'failed') throw new Error(job.error || '安裝失敗。');
    await new Promise((resolve) => setTimeout(resolve, 400));
    let next;
    try { next = (await apiGet('/api/tools/update/progress')).job; missed = 0; }
    catch (err) { if (++missed >= 5) throw err; continue; }
    if (!next || next.id !== job.id) throw new Error('找不到安裝工作，請重新檢查更新。');
    job = next;
  }
}
// 重新開啟頁面時安裝還沒做完：接著顯示進度
async function resumeInstall() {
  let job, queue;
  try { ({ job, queue } = await apiGet('/api/tools/update/progress')); } catch (_) { return; }
  if (queue && queue.running) { updateQueue = queue; followUpdateQueue(); return; }   // 全部更新還在進行：背景跟著，按「更新中…」看進度
  if (!job || job.state !== 'running') return;
  const id = job.toolId, name = job.name || id;
  state.busy[id] = 'update';
  openInstallProgress(name, job, job.kind === 'hub');
  try {
    const result = await followInstall(job);
    if (job.kind === 'hub') { await openUpdatedHub(result); return; }
    toast('ok', `${name} v${result.version} 已安裝。`);
  } catch (err) {
    installFailed(name, job.kind === 'catalog' ? '安裝' : '更新', err);
  } finally {
    closeInstallProgress();
    updateChecks.delete(id);
    delete state.busy[id];
    await refresh();
  }
}
// Hub 更新完：新的 Hub 會接手原本的網址，等它回應再重新載入；等不到就開它目前的網址
async function openUpdatedHub(result) {
  state.hubClosed = true;
  $('installProgressTitle').textContent = 'Hub';
  if (!installProgress.open) installProgress.showModal();
  $('installProgressStatus').textContent = '正在重新開啟 Hub…';
  $('installCancel').classList.add('tb-hidden');
  let base = result.url;
  for (let i = 0; i < 40; i++) {
    await new Promise((resolve) => setTimeout(resolve, 500));
    try {
      if ((await apiGet('/api/health')).pid === result.pid) { base = location.origin; break; }
    } catch (_) { /* 舊的已關閉、新的還沒接手 */ }
  }
  location.replace(`${base}/?page=settings${inAppWindow ? '&window=app' : ''}`);
}

// ---------- 更新說明（GitHub Release 內文；伺服器有一小時快取）----------
const releaseLists = new Map();   // id → { pending, done, releases, error, expires }
function hasFeature(name) { return Boolean(state.hub && Array.isArray(state.hub.features) && state.hub.features.includes(name)); }
function fmtReleaseDate(text) {
  const d = new Date(text);
  return Number.isNaN(d.getTime()) ? '' : `${d.getFullYear()}/${d.getMonth() + 1}/${d.getDate()}`;
}
function ensureReleases(tool) {
  let entry = releaseLists.get(tool.id);
  if (entry && (entry.pending || entry.expires > Date.now())) return entry;
  entry = { pending: true, releases: entry ? entry.releases : null, error: '' };
  releaseLists.set(tool.id, entry);
  // 同一個工具正在檢查更新時等它查完，直接用它的快取，不多查一次 GitHub
  entry.done = Promise.resolve(updateChecks.get(tool.id)?.done)
    .then(() => apiPost('/api/tools/update/check', { id: tool.id, list: true }))
    .then((r) => {
      if (r.status === 'error') throw new Error(r.message);
      entry.releases = r.releases || [];
      entry.expires = Date.now() + 30 * 60000;
    }).catch((err) => {
      entry.error = err.message || '無法連到 GitHub';
      entry.expires = Date.now() + 60000;
    }).finally(() => { entry.pending = false; });
  return entry;
}

const notesDialog = $('notesDialog');
let notesFor = null;
async function showNotes(tool) {
  if (!hasFeature('release-notes')) { toast('warn', RESTART_MSG, 7000); return; }
  const mine = notesFor = { tool };
  const canPick = tool.id !== 'dev-toolbox' && hasFeature('tool-versions');
  $('notesTitle').textContent = `${tool.name}：${canPick ? '版本與更新說明' : '更新說明'}`;
  $('notesSub').textContent = tool.version ? `目前安裝 v${tool.version}${tool.held ? '（停在這一版，不提醒更新）' : ''}` : '尚未安裝';
  const known = releaseLists.get(tool.id);
  if (known && known.error) known.expires = 0;   // 上次失敗：打開視窗就再試一次
  const entry = ensureReleases(tool);
  const setState = (text) => {
    $('notesState').textContent = text;
    $('notesState').classList.toggle('tb-hidden', !text);
    $('notesBody').classList.toggle('tb-hidden', Boolean(text));
    $('notesLink').classList.toggle('tb-hidden', Boolean(text));
    if (text) $('notesApply').classList.add('tb-hidden');
  };
  setState(entry.releases && entry.releases.length ? '' : '讀取中…');
  if (entry.releases && entry.releases.length) paintNotes(tool, entry.releases);
  if (!notesDialog.open) notesDialog.showModal();
  if (!entry.pending) { if (!entry.releases?.length) setState(entry.error || '還沒有發布過正式版。'); return; }
  const had = Boolean(entry.releases && entry.releases.length);
  await entry.done;
  if (notesFor !== mine || !notesDialog.open) return;
  if (!entry.releases || !entry.releases.length) { setState(entry.error ? `查不到更新說明：${entry.error}` : '還沒有發布過正式版。'); return; }
  setState('');
  if (!had) paintNotes(tool, entry.releases);
}
// 視窗下方的按鈕：依選的版本決定安裝、更新到、退回、切換或不能裝
function paintPick(tool, r) {
  const btn = $('notesApply'), tip = $('notesTip');
  const usable = tool.id !== 'dev-toolbox' && hasFeature('tool-versions');
  btn.classList.toggle('tb-hidden', !usable);
  tip.classList.add('tb-hidden');
  tip.classList.remove('tb-callout--warn');
  if (!usable) return;
  const setTip = (text, warn) => { tip.textContent = text; tip.classList.toggle('tb-callout--warn', Boolean(warn)); tip.classList.toggle('tb-hidden', !text); };
  const current = r.version === tool.version;
  const older = tool.version && compareVersions(r.version, tool.version) < 0;
  btn.disabled = current || Boolean(r.blocked) || !(r.installable || r.stored || r.bundled) || Boolean(state.busy[tool.id]) || unsure(tool);
  btn.textContent = current ? '目前版本' : r.blocked ? '不能退回' : r.bundled ? `改回 v${r.version}` : !(r.installable || r.stored) ? '沒有安裝套件'
    : !tool.version ? `安裝 v${r.version}` : older ? `退回 v${r.version}` : `更新到 v${r.version}`;
  btn.onclick = () => pickVersion(tool, r);
  if (current) return;
  if (unsure(tool)) setTip(unsureText(tool), true);
  else if (r.blocked) setTip(r.blocked, true);
  else if (r.bundled) setTip('這是工具資料夾裡原本的版本，不用下載。');
  else if (!(r.installable || r.stored)) setTip('這一版發布時沒有附 Hub 能安裝的套件。', true);
  else if (older) setTip('退回後會停在這一版，不再提醒更新；要更新時再從這裡選新版。工具的資料和設定不會跟著退回。');
}

function compareVersions(a, b) {
  const x = a.split('.').map(Number), y = b.split('.').map(Number);
  for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return x[i] - y[i];
  return 0;
}

async function pickVersion(tool, r) {
  const live = state.tools.find((t) => t.id === tool.id);
  if (!live || state.busy[tool.id] || installBusy()) return;
  const { id, name } = tool;
  const running = live.running;
  if (running && !running.managed) { toast('warn', '請先關閉在 Hub 外啟動的工具，再換版本。', 7000); return; }
  const btn = $('notesApply'), mine = notesFor;
  btn.disabled = true;
  btn.classList.add('is-busy');
  let offer;
  try { ({ offer } = await apiPost('/api/tools/update/pick', { id, version: r.version })); }
  catch (err) {
    if (notesFor === mine) { $('notesTip').textContent = err.message; $('notesTip').classList.add('tb-callout--warn'); $('notesTip').classList.remove('tb-hidden'); btn.disabled = false; }
    return;
  } finally { btn.classList.remove('is-busy'); }
  if (running) await freshTools();
  const shown = state.tools.find((t) => t.id === id) || live;   // 確認視窗列的工作以這一刻為準
  if (notesFor !== mine || !notesDialog.open) return;   // 等待時關掉視窗或換看別的工具
  notesDialog.close();
  const older = tool.version && compareVersions(r.version, tool.version) < 0;
  const verb = !tool.version ? '安裝' : older ? '退回' : '更新';
  const details = [
    tool.version ? `${name} v${tool.version} → v${offer.version}` : `${name} v${offer.version}`,
    offer.stored ? '本機已有這一版，不用下載。' : packageDetails(offer),
    running ? `工具會重新啟動。${interruptNote([shown])}` : '',
    older ? '工具的資料和設定不會跟著退回；新版改過格式的資料，舊版可能讀不到。' : '',
    offer.hold ? '會停在這一版，不再提醒更新。' : '',
  ].filter(Boolean).join('\n\n');
  const confirmed = running ? confirmedJobs(shown) : {};
  if (!await confirmDialog(`${verb} ${name}`, details, { label: offer.stored ? '切換版本' : '下載並安裝', icon: older ? 'history' : 'download' })) return;
  state.busy[id] = 'update';
  renderAll();
  try {
    const { result } = await downloadAndInstall(name, { id, version: offer.version, pick: true, restart: Boolean(running), ...confirmed });
    destroyFrame(id);
    toast('ok', `${name} 已${verb === '更新' ? '更新至' : verb === '退回' ? '退回' : '安裝'} v${result.version}。`);
  } catch (err) {
    installFailed(name, verb, err);
  } finally {
    updateChecks.delete(id);
    releaseLists.delete(id);
    delete state.busy[id];
    await refresh();
    renderAll();
  }
}

function paintNotes(tool, list) {
  // 資料夾內附的版本：標出來；不在 GitHub 清單上（還沒發布）也要能改回去
  const own = tool.source === 'bundled' || tool.source === 'import' ? tool.bundledVersion : '';
  const releases = list.map((r) => ({ ...r, bundled: r.version === own }));
  if (own && own !== tool.version && !releases.some((r) => r.bundled)) {
    releases.push({ version: own, date: '', notes: '工具資料夾裡的版本，GitHub 上沒有這一版的說明。', page: '', bundled: true });
    releases.sort((a, b) => compareVersions(b.version, a.version));
  }
  const pick = (r) => {
    $('notesList').querySelectorAll('button').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.version === r.version)));
    $('notesHead').textContent = `v${r.version} 的更新說明`;
    mdRender($('notesText'), r.notes.trim() || '這一版沒有寫更新說明。');
    $('notesText').scrollTop = 0;
    $('notesLink').classList.toggle('tb-hidden', !r.page);
    if (r.page) $('notesLink').href = r.page;
    paintPick(tool, r);
  };
  $('notesList').replaceChildren(...releases.map((r, i) => {
    const b = el('button', 'hub-notes__ver');
    b.type = 'button';
    b.dataset.version = r.version;
    const top = el('span', 'hub-notes__ver-top');
    top.append(el('strong', '', 'v' + r.version));
    if (r.version === tool.version) top.append(el('span', 'tb-badge tb-badge--ok', '目前'));
    else if (i === 0) top.append(el('span', 'tb-badge tb-badge--accent', '最新'));
    if (r.version !== tool.version && r.bundled) top.append(el('span', 'tb-badge', '內附'));
    else if (r.version !== tool.version && r.stored) top.append(el('span', 'tb-badge', '本機已有'));
    b.append(top, el('small', '', fmtReleaseDate(r.date)));
    b.addEventListener('click', () => pick(r));
    return b;
  }));
  pick(releases.find((r) => r.version === tool.version) || releases[0]);
  requestAnimationFrame(() => $('notesList').querySelector('[aria-pressed="true"]')?.scrollIntoView({ block: 'nearest', inline: 'nearest' }));
}
$('notesClose').addEventListener('click', () => notesDialog.close());
notesDialog.addEventListener('click', (ev) => { if (ev.target === notesDialog) notesDialog.close(); });
$('hubNotes').addEventListener('click', () => { const hub = hubUpdateTarget(); if (hub) showNotes(hub); });

function renderUpdateButton(button, tool) {
  const check = ensureUpdateCheck(tool);
  const offer = check?.offer;
  const updating = Boolean(tool && state.busy[tool.id] === 'update');
  button.classList.toggle('tb-hidden', !offer);
  // 啟動／停止等其他處理中只停用按鈕，文字維持「下載更新」；真的在更新時才顯示「下載並安裝中…」
  button.disabled = !offer || Boolean(tool && (state.busy[tool.id] || unsure(tool)));
  button.title = tool && unsure(tool) ? unsureText(tool) : '';
  button.textContent = offer ? (updating ? '下載並安裝中…' : `下載更新 v${offer.version}`) : '';
}

// 需要時向伺服器檢查更新（有快取），回傳目前的檢查狀態；檢查完成會 renderAll()
function ensureUpdateCheck(tool) {
  let check = tool && updateChecks.get(tool.id);
  if (tool && (!check || check.current !== tool.version || (!check.pending && check.expires < Date.now() && !state.busy[tool.id]))) {
    check = { current: tool.version, pending: true, force: Boolean(check && check.force) };
    updateChecks.set(tool.id, check);
    check.done = apiPost('/api/tools/update/check', { id: tool.id, force: Boolean(check.force) }).then(({ update, status, message, runFrom }) => {
      check.offer = tool.held ? null : update;   // 使用者選定要停在這一版：不提醒更新
      // 新伺服器回 status（available／latest／error）；舊伺服器沒有，就用有沒有 update 判斷
      check.status = status || (update ? 'available' : 'latest');
      check.message = message || '';
      check.runFrom = runFrom || '';
      check.expires = Date.now() + (check.status === 'error' ? 1 : update ? 8 : 5) * 60000;
    }).catch((err) => {
      check.status = 'error';
      check.message = err.message;
      check.restart = err.code === 'HUB_RESTART';
      check.expires = Date.now() + 60000;
    }).finally(() => {
      check.pending = false;
      renderAll();
    });
  }
  return check;
}

async function applyUpdate(tool) {
  if (!tool || askingJobs || state.busy[tool.id] || !els.confirmBackdrop.classList.contains('tb-hidden') || installBusy()) return;
  const { id, name, version } = tool;
  const check = updateChecks.get(id);
  const update = check?.offer;
  if (!update || check.current !== version || check.expires < Date.now()) { renderAll(); return; }
  const isHub = id === 'dev-toolbox';
  if (isHub || tool.running) {
    await freshTools();
    if (!isHub) tool = state.tools.find((t) => t.id === id) || tool;
  }
  const running = tool.running;
  if (running && !running.managed) {
    toast('warn', '請先關閉在 Hub 外啟動的工具，再安裝更新。', 7000);
    return;
  }
  const details = [
    `${name} v${version} → v${update.version}`,
    packageDetails(update),
    isHub ? hubRestartNote()
      : running ? `下載期間可以照常使用，裝好後工具會重新啟動。${interruptNote([tool])}` : '',
  ].filter(Boolean).join('\n\n');
  const confirmed = !isHub && running ? confirmedJobs(tool) : {};
  if (!await confirmDialog('下載並安裝更新', details, { label: '下載並安裝', icon: 'download', notes: update.notes,
    link: update.page ? { url: update.page } : null })) return;
  state.busy[id] = 'update';
  renderAll();
  try {
    const { result } = await downloadAndInstall(name, { id, version: update.version, restart: isHub || Boolean(running), ...confirmed });
    if (isHub) {
      await openUpdatedHub(result);
      return;
    }
    destroyFrame(id);
    toast('ok', `${name} 已更新至 v${result.version}。`);
  } catch (err) {
    installFailed(name, '更新', err);
  } finally {
    updateChecks.delete(id);
    delete state.busy[id];
    await refresh();
    renderAll();
  }
}

// ---------- 全部更新 ----------
// 依序安裝在 Hub 背景進行（/api/tools/update/all），關掉視窗也會做完；有工作在進行的工具由 Hub 跳過
const updateAllDialog = $('updateAllDialog');
let updateQueue = null;     // 正在看的佇列（Hub 回傳的 queue）；null＝還在選工具
function updatableTools() { return state.tools.filter((t) => t.canUpdate && t.installed && updateOffer(t)); }
function renderUpdateAllButton() {
  const n = updatableTools().length;
  const running = Boolean(updateQueue && updateQueue.running);
  $('updateAll').classList.toggle('tb-hidden', !hasFeature('update-all') || (!n && !running));
  $('updateAllText').textContent = running ? '更新中…' : `全部更新（${n}）`;
}
function updateRow(t, version, from) {
  const li = el('li', 'hub-update-list__row');
  const text = el('span', 'hub-update-list__text');
  text.append(el('strong', '', t.name), el('span', 'tb-muted tb-small', from ? `v${from} → v${version}` : version ? `v${version}` : ''));
  li.append(text);
  return li;
}
// 同一個視窗：全部更新，或一次安裝多個官方工具
let listInstall = false;
function setListMode(install) {
  listInstall = install;
  $('updateAllTitle').textContent = install ? '安裝多個工具' : '全部更新';
  $('updateAllPick').classList.toggle('tb-hidden', !install);
}
async function openInstallMany() {
  if (updateQueue && updateQueue.running) { openUpdateAll(); return; }
  if (askingJobs || updateAllDialog.open || installBusy()) return;
  const tools = state.tools.filter((t) => t.source === 'catalog' && !state.busy[t.id]);
  if (!tools.length) return;
  updateQueue = null;
  setListMode(true);
  $('updateAllAll').checked = false;
  $('updateAllAll').disabled = false;
  $('updateAllList').replaceChildren(...tools.map((t) => {
    const li = updateRow(t, '', '');
    const note = el('span', 'tb-small tb-muted', '檢查中…');
    li.firstChild.append(note);
    const box = el('input');
    box.type = 'checkbox';
    box.value = t.id;
    box.disabled = true;
    const label = el('label', 'tb-check hub-update-list__pick');
    label.append(box, ...li.childNodes);
    li.append(label);
    const check = ensureUpdateCheck(t);
    Promise.resolve(check.done).then(() => {
      const offer = check.offer;
      note.textContent = offer ? [`v${offer.version}`, packageDetails(offer)].filter(Boolean).join(' · ') : check.message || '目前沒有相容的安裝套件。';
      note.classList.toggle('hub-update-list__warn', !offer);
      note.classList.toggle('tb-muted', Boolean(offer));
      box.disabled = !offer;
      if (!offer) return;
      box.dataset.version = offer.version;
      box.checked = $('updateAllAll').checked;
      if (box.isConnected) syncUpdateAllStart();
    });
    return li;
  }));
  $('updateAllSub').textContent = '勾選要安裝的工具，Hub 會在背景一個一個安裝。';
  $('updateAllClose').textContent = '取消';
  $('updateAllStart').classList.remove('tb-hidden');
  syncUpdateAllStart();
  updateAllDialog.showModal();
}
$('updateAllAll').addEventListener('change', (ev) => {
  $('updateAllList').querySelectorAll('input:not(:disabled)').forEach((b) => { b.checked = ev.target.checked; });
  syncUpdateAllStart();
});
async function openUpdateAll() {
  if (updateQueue && updateQueue.running) { renderUpdateQueue(null); updateAllDialog.showModal(); return; }
  if (askingJobs || updateAllDialog.open || installBusy()) return;
  await freshTools();
  updateQueue = null;
  setListMode(false);
  const tools = updatableTools();
  if (!tools.length) { toast('info', '沒有要更新的工具。'); return; }
  $('updateAllList').replaceChildren(...tools.map((t) => {
    const offer = updateOffer(t), jobs = toolJobs(t).length;
    const li = updateRow(t, offer.version, t.version);
    const box = el('input');
    box.type = 'checkbox';
    box.value = t.id;
    box.dataset.version = offer.version;
    const blocked = unsure(t) ? `port ${t.port} 上的程式沒有回應，無法確認是不是還在執行`
      : t.running && !t.running.managed ? '在 Hub 外啟動，請先關閉'
      : jobs ? `有 ${jobs} 個工作在進行，這次不更新`
      : t.running && t.jobs && t.jobsInfo && t.jobsInfo.status !== 'ok' ? '查不到目前的工作狀態，這次不更新' : state.busy[t.id] ? '處理中' : '';
    box.checked = !blocked;
    box.disabled = Boolean(blocked);
    const note = blocked || (t.running ? (t.jobs ? '執行中，會重新啟動' : '執行中，會重新啟動；如果有進行中的工作會被中斷') : packageDetails(offer));
    li.firstChild.append(el('span', 'tb-small ' + (blocked || (t.running && !t.jobs) ? 'hub-update-list__warn' : 'tb-muted'), note));
    const label = el('label', 'tb-check hub-update-list__pick');
    label.append(box, ...li.childNodes);
    li.append(label);
    return li;
  }));
  $('updateAllSub').textContent = '會一個一個依序安裝，失敗的會改回原本的版本。Hub 自己的更新在設定 › 關於。';
  $('updateAllClose').textContent = '取消';
  $('updateAllStart').classList.remove('tb-hidden');
  syncUpdateAllStart();
  updateAllDialog.showModal();
}
function pickedUpdates() { return [...$('updateAllList').querySelectorAll('input:checked')].map((b) => ({ id: b.value, version: b.dataset.version })); }
function syncUpdateAllStart() {
  const n = pickedUpdates().length;
  $('updateAllStart').disabled = !n;
  $('updateAllStart').textContent = listInstall ? (n ? `安裝 ${n} 個工具` : '開始安裝') : n ? `更新 ${n} 個工具` : '開始更新';
}
const QUEUE_STATE = { wait: ['', '等待中'], check: ['accent', '確認工作狀態'], run: ['accent', '安裝中'], cancel: ['', '已取消'], done: ['ok', '完成'], skip: ['warn', '已跳過'], fail: ['danger', '失敗'] };
function renderUpdateQueue(job) {
  const q = updateQueue, count = (s) => q.rows.filter((r) => r.state === s).length;
  $('updateAllList').replaceChildren(...q.rows.map((r) => {
    const li = updateRow(r, r.version, r.from);
    let [tone, label] = QUEUE_STATE[r.state] || ['', r.state];
    if (r.state === 'run' && job && job.toolId === r.id) {
      label = job.stage === 'download' && job.total > 0 ? `下載中 ${Math.min(100, Math.floor(job.received * 100 / job.total))}%` : job.stage === 'verify' ? '驗證檔案中' : '安裝中';
    }
    if (r.note) li.firstChild.append(el('span', 'tb-small hub-update-list__warn', r.note));
    li.append(el('span', 'tb-badge' + (tone ? ` tb-badge--${tone}` : ''), label));
    return li;
  }));
  setListMode(q.rows.every((r) => !r.from));
  $('updateAllPick').classList.add('tb-hidden');
  $('updateAllSub').textContent = q.running ? `可以關掉這個視窗，Hub 會在背景繼續${listInstall ? '安裝' : '更新'}。` : queueSummary(q);
  $('updateAllStart').classList.add('tb-hidden');
  $('updateAllClose').textContent = '關閉';
  function queueSummary() {
    return [`完成 ${count('done')} 個`, count('skip') && `跳過 ${count('skip')} 個`, count('fail') && `失敗 ${count('fail')} 個`, count('cancel') && `取消 ${count('cancel')} 個`].filter(Boolean).join('，') + '。';
  }
}
async function followUpdateQueue() {
  const finished = new Set();
  for (let missed = 0; ;) {
    const q = updateQueue;
    let job = null;
    try {
      const r = await apiGet('/api/tools/update/progress');
      missed = 0;
      if (!r.queue || r.queue.id !== q.id) break;
      updateQueue = r.queue; job = r.job;
    } catch (_) { if (++missed >= 5) { updateQueue = { ...q, running: false }; break; } }
    installNow = job && job.state === 'running' ? job : null;
    for (const r of updateQueue.rows) {
      if (r.state === 'run' || r.state === 'check') state.busy[r.id] = 'update';
      else if (['done', 'skip', 'fail', 'cancel'].includes(r.state) && !finished.has(r.id)) {
        finished.add(r.id);
        if (r.state === 'done') { destroyFrame(r.id); releaseLists.delete(r.id); }
        updateChecks.delete(r.id);
        delete state.busy[r.id];
        await refresh();
      }
    }
    renderUpdateQueue(job);
    renderInstallBar();
    renderAll();
    if (!updateQueue.running) break;
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  installNow = null;
  renderInstallBar();
  for (const r of updateQueue.rows) if (!finished.has(r.id)) delete state.busy[r.id];
  await refresh();
  renderAll();
  if (!updateAllDialog.open) toast(updateQueue.rows.some((r) => r.state === 'fail') ? 'warn' : 'ok', `${listInstall ? '安裝多個工具' : '全部更新'}：${$('updateAllSub').textContent}`, 7000);
}
$('updateAll').addEventListener('click', openUpdateAll);
$('updateAllList').addEventListener('change', syncUpdateAllStart);
$('updateAllClose').addEventListener('click', () => updateAllDialog.close());
$('updateAllStart').addEventListener('click', async () => {
  const items = pickedUpdates();
  $('updateAllStart').disabled = true;
  try {
    updateQueue = (await apiPost('/api/tools/update/all', { items })).queue;
  } catch (err) {
    updateAllDialog.close();
    for (const it of items) updateChecks.delete(it.id);   // 多半是檢查結果過期：重查
    toast('danger', `無法開始${listInstall ? '安裝' : '更新'}：${err.message}`, 7000);
    renderAll();
    return;
  }
  renderUpdateQueue(null);
  followUpdateQueue();
});

// ---------- 外觀也存一份在 Hub ----------
// localStorage 跟著網址（含 port）走，Hub 換 port 時會讀不到。畫面先用 localStorage 的值，
// 開啟時再對一次 Hub 存的，不同就以 Hub 的為準；Hub 還沒存過就把目前的送過去。
// 這個網址沒有任何設定時不送：從 0.6.0 更新後會先換到別的 port，送出預設值會蓋掉原本網址的外觀。
let lookReady = false, lookTimer = 0;
function currentLook() {
  const { mode, accent, style } = TbTheme.get();
  return { theme: mode, accent, style, bg: savedBg(), side: load('hub.side') === 'collapsed' ? 'collapsed' : 'expanded' };
}
function saveLook() {
  if (!lookReady || state.hubClosed) return;
  clearTimeout(lookTimer);
  lookTimer = setTimeout(() => {
    apiPost('/api/settings', { look: currentLook() }).catch(() => { /* 只影響換網址後的記憶 */ });
  }, 400);
}
function syncLook(settings) {
  const saved = settings && settings.look, now = currentLook();
  if (saved) {
    if (saved.bg && saved.bg !== now.bg && BG_NAMES[saved.bg]) save('hub.bg', saved.bg);
    if (saved.side && saved.side !== now.side) setSideCollapsed(saved.side === 'collapsed');
    if (saved.theme !== now.theme) TbTheme.set(saved.theme);
    if (saved.accent !== now.accent) TbTheme.setAccent(saved.accent);
    if (saved.style !== now.style) TbTheme.setStyle(saved.style);
    applyHubBg();
    syncBgControls();
  }
  lookReady = true;
  const chosen = ['tb.theme', 'tb.accent', 'tb.style', 'hub.bg', 'hub.side'].some((k) => load(k) !== null);
  if (!saved && chosen && settings && 'look' in settings) saveLook();
}

// ---------- 設定：外觀 ----------
function buildSwatches() {
  els.swatches.innerHTML = '';
  for (const k of TbTheme.accents) {
    const b = el('button', 'tb-swatch');
    b.type = 'button';
    b.dataset.accent = k;
    b.title = ACCENT_NAMES[k] || k;
    b.setAttribute('aria-label', b.title);
    b.addEventListener('click', () => TbTheme.setAccent(k));
    els.swatches.appendChild(b);
  }
}
// 風格預覽卡：每張是一個小縮圖（側欄＋卡片＋按鈕，顏色寫在 hub.css 的 .hub-look--<風格>）
function buildLookCards() {
  const box = $('lookCards');
  box.innerHTML = '';
  for (const k of TbTheme.styles) {
    const [name, desc] = LOOKS[k] || [k, ''];
    const b = el('button', `hub-look hub-look--${k}`);
    b.type = 'button';
    b.dataset.look = k;
    b.setAttribute('role', 'radio');
    const thumb = el('span', 'hub-look__thumb');
    thumb.setAttribute('aria-hidden', 'true');
    thumb.innerHTML = '<span class="hub-look__side"></span><span class="hub-look__main"><span class="hub-look__card"></span>'
      + '<span class="hub-look__card hub-look__card--2"></span><span class="hub-look__btn"></span></span>';
    const text = el('span', 'hub-look__text');
    text.append(el('span', 'hub-look__name', name), el('span', 'hub-look__desc', desc));
    b.append(thumb, text);
    if (k === 'lite') b.appendChild(el('span', 'tb-badge tb-badge--accent hub-look__tag', '預設'));
    b.addEventListener('click', () => TbTheme.setStyle(k));
    box.appendChild(b);
  }
  // 方向鍵在風格之間移動（radiogroup）
  box.addEventListener('keydown', (ev) => {
    const items = [...box.querySelectorAll('.hub-look')];
    const i = items.indexOf(document.activeElement);
    if (i < 0) return;
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[ev.key];
    if (!step) return;
    ev.preventDefault();
    const next = items[(i + step + items.length) % items.length];
    next.focus();
    TbTheme.setStyle(next.dataset.look);
  });
}
function syncThemeControls() {
  const t = TbTheme.get();
  document.querySelectorAll('[data-mode]').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.mode === t.mode)));
  els.swatches.querySelectorAll('.tb-swatch').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.accent === t.accent)));
  $('lookCards').querySelectorAll('.hub-look').forEach((b) => {
    const on = b.dataset.look === t.style;
    b.setAttribute('aria-checked', String(on));
    b.tabIndex = on ? 0 : -1;
  });
  els.bgSeg.classList.toggle('tb-hidden', t.style !== 'classic');
  applyHubBg();
  syncMenuTheme();
  syncBgControls();
  renderStatusBar();
}
document.querySelectorAll('[data-mode]').forEach((b) => b.addEventListener('click', () => TbTheme.set(b.dataset.mode)));
document.addEventListener('tb-theme-change', () => { syncThemeControls(); postThemeToFrames(); saveLook(); });

// ---------- 經典風格的配色（localStorage hub.bg；hub-bg.js 繪製前先套） ----------
function setBg(v) {
  if (!BG_NAMES[v]) return;
  save('hub.bg', v);
  applyHubBg();
  syncBgControls();
  postThemeToFrames();
  saveLook();
}
function syncBgControls() {
  const cur = savedBg();
  els.bgSeg.querySelectorAll('[data-bg]').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.bg === cur)));
}
els.bgSeg.querySelectorAll('[data-bg]').forEach((b) => b.addEventListener('click', () => setBg(b.dataset.bg)));

// ---------- 設定頁左側選單 ----------
const SET_TABS = ['general', 'look', 'python', 'update', 'advanced', 'about'];
function setSettingsTab(tab) {
  if (!SET_TABS.includes(tab)) tab = 'look';
  state.setTab = tab;
  save('hub.setTab', tab);
  document.querySelectorAll('#setNav [data-set]').forEach((b) => {
    if (b.dataset.set === tab) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current');
  });
  document.querySelectorAll('[data-set-panel]').forEach((p) => { p.hidden = p.dataset.setPanel !== tab; });
  if (state.page === 'settings') setUrl();
  showSettingsTab();
}
// 窄版的設定分類是橫向捲動：把目前的分類捲進畫面（設定頁顯示中才有作用）
function showSettingsTab() {
  const nav = $('setNav');
  const item = nav.querySelector('[aria-current="page"]');
  if (item && nav.scrollWidth > nav.clientWidth) item.scrollIntoView({ block: 'nearest', inline: 'center' });
}
document.querySelectorAll('#setNav [data-set]').forEach((b) => b.addEventListener('click', () => setSettingsTab(b.dataset.set)));
$('setNav').addEventListener('keydown', (ev) => {
  const step = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[ev.key];
  if (!step) return;
  ev.preventDefault();
  const tabs = [...document.querySelectorAll('#setNav [data-set]')];
  const i = Math.max(0, tabs.findIndex((b) => b.dataset.set === state.setTab));
  const next = tabs[(i + step + tabs.length) % tabs.length];
  setSettingsTab(next.dataset.set);
  next.focus();
});

// ---------- 底部狀態列（只在「深色專業」風格顯示，見 hub.css） ----------
function renderStatusBar() {
  const bar = $('statusBar');
  if (!bar || TbTheme.get().style !== 'pro') return;
  const hubText = state.hub ? `127.0.0.1:${state.hub.port}` : location.host;
  $('sbHub').lastElementChild.textContent = state.hubClosed ? 'Hub 已關閉' : hubText;
  const tools = visibleTools().filter((t) => !t.url);
  const run = tools.filter((t) => t.running).length;
  $('sbRun').lastElementChild.textContent = state.loaded ? `${run} / ${tools.length} 個工具執行中` : '讀取中…';
  $('sbRun').firstElementChild.className = run ? 'tb-dot tb-dot--ok' : 'tb-dot';
  const busy = Object.entries(state.busy);
  $('sbJob').classList.toggle('tb-hidden', !busy.length);
  if (busy.length) {
    const [id, action] = busy[0];
    const t = toolById(id) || (id === 'dev-toolbox' ? { name: 'Hub' } : { name: id });
    $('sbJob').lastElementChild.textContent = `${t.name}：${busyLabel(action) || '處理中…'}`;
  }
  const { style, resolved } = TbTheme.get();
  $('sbLook').textContent = `${(LOOKS[style] || [style])[0]} · ${resolved === 'dark' ? '深色' : '淺色'}`;
}
$('sbSearch').addEventListener('click', () => openPalette());

// ---------- 元件範例頁 ----------
let kitFrame = null;
function kitUrl() {
  const q = new URLSearchParams(TbTheme.query());
  q.set('embedded', '1');
  return `/kit-demo/demo.html?${q}`;
}
function setKitTab(tab) {
  state.kitTab = tab === 'versions' ? 'versions' : 'demo';
  document.querySelectorAll('[data-kit-tab]').forEach((b) => {
    b.setAttribute('aria-selected', String(b.dataset.kitTab === state.kitTab));
    b.setAttribute('aria-pressed', String(b.dataset.kitTab === state.kitTab));
  });
  document.querySelectorAll('[data-kit-pane]').forEach((p) => { p.hidden = p.dataset.kitPane !== state.kitTab; });
  renderKit();
}
document.querySelectorAll('[data-kit-tab]').forEach((b) => b.addEventListener('click', () => setKitTab(b.dataset.kitTab)));
$('kitPopout').addEventListener('click', () => {
  const q = new URLSearchParams(TbTheme.query());   // 獨立開啟：不帶 embedded，示範頁自己的風格切換可用
  window.open(`/kit-demo/demo.html?${q}`, '_blank', 'noopener');
});
function verParts(v) { return String(v || '').split('.').map((n) => parseInt(n, 10) || 0); }
function renderKit() {
  const hubKit = state.hub && state.hub.uiKit;
  $('kitVersion').textContent = hubKit ? `　目前 ui-kit v${hubKit}` : '';
  if (state.kitTab === 'demo') {
    if (!kitFrame) {
      const box = $('kitDemo');
      if (state.hub && Array.isArray(state.hub.features) && !state.hub.features.includes('kit-demo')) {
        box.replaceChildren(el('div', 'tb-callout', RESTART_MSG));
        return;
      }
      kitFrame = el('iframe', 'hub-kit__frame');
      kitFrame.title = 'ui-kit 元件範例';
      kitFrame.setAttribute('referrerpolicy', 'no-referrer');
      kitFrame.addEventListener('load', () => kitFrame.contentWindow?.postMessage(themeMessage(), location.origin));
      kitFrame.src = kitUrl();
      box.replaceChildren(kitFrame);
    }
    return;
  }
  const body = $('kitTable');
  body.innerHTML = '';
  const rows = [{ name: 'Dev-Toolbox Hub', version: state.hub?.version, uiKit: hubKit, hub: true }]
    .concat(visibleTools().filter((t) => !t.url && t.installed));
  for (const t of rows) {
    const tr = el('tr');
    const name = el('td');
    name.innerHTML = t.hub ? icon('terminal', { size: 15 }) : toolIconHtml(t, { size: 15 });
    name.appendChild(el('span', 'hub-kit__name', t.name));
    tr.appendChild(name);
    tr.appendChild(el('td', 'tb-mono', t.version ? `v${t.version}` : '—'));
    tr.appendChild(el('td', 'tb-mono', t.uiKit ? `v${t.uiKit}` : '—'));
    const st = el('td');
    const major = verParts(t.uiKit)[0];
    st.appendChild(!t.uiKit ? el('span', 'tb-badge', t.uiKit === undefined ? '需要重新啟動 Hub' : '讀不到')
      : major >= 4 ? el('span', 'tb-badge tb-badge--ok', '支援新風格')
      : el('span', 'tb-badge tb-badge--warn', '舊版，用相近配色'));
    tr.appendChild(st);
    body.appendChild(tr);
  }
}

// ---------- 設定：Python ----------
function pyMode() {
  const r = document.querySelector('input[name=pyMode]:checked');
  return r ? r.value : 'auto';
}
function setPyMode(m) {
  document.querySelectorAll('input[name=pyMode]').forEach((r) => { r.checked = r.value === m; });
  els.pyManual.classList.toggle('tb-hidden', m !== 'manual');
}
document.querySelectorAll('input[name=pyMode]').forEach((r) => r.addEventListener('change', () => {
  setPyMode(pyMode());
  if (pyMode() === 'manual') els.pyPath.focus();
}));

function pyRow(iconName, title, sub, badge) {
  const row = el('div', 'tb-list__item');
  row.innerHTML = icon(iconName, { size: 16 });
  const main = el('div', 'tb-list__main');
  main.appendChild(el('div', 'tb-list__title', title));
  const subEl = el('div', 'tb-list__sub tb-mono hub-py-path', sub);
  subEl.title = sub;   // 滑過看完整路徑；可以選取複製
  main.appendChild(subEl);
  row.appendChild(main);
  if (badge) row.appendChild(el('span', 'tb-badge tb-badge--accent', badge));
  return row;
}

function renderPySources(data) {
  els.pySources.innerHTML = '';
  const auto = (data.sources || []).filter((c) => c.source !== 'settings'); // 指定路徑在下方另外處理
  const used = auto.find((c) => c.usable);
  for (const c of auto) {
    const iconName = c.usable ? 'circle-check' : (c.found ? 'triangle-alert' : 'x');
    const sub = c.found ? [c.path, c.version, c.message].filter(Boolean).join(' · ') : '找不到';
    els.pySources.appendChild(pyRow(iconName, c.label, sub, used && c.source === used.source ? '會使用' : ''));
  }
  for (const t of data.tools || []) {
    if (t.source === 'venv') els.pySources.appendChild(pyRow(TOOL_ICONS[t.id] || 'square', `${t.name} 用自己的 .venv`, t.path, ''));
  }
  if (!els.pySources.children.length) els.pySources.appendChild(el('div', 'tb-muted tb-small', '偵測不到任何 Python。'));
}

async function loadPython() {
  els.pySources.innerHTML = '';
  els.pySources.appendChild(el('div', 'tb-muted tb-small', '偵測中…'));
  try {
    const [s, p] = await Promise.all([apiGet('/api/settings'), apiGet('/api/python')]);
    state.settings = s.settings || { pythonPath: '' };
    renderKeepTools();
    renderShowKit();
    renderAppWindow();
    renderAutoStart();
    renderNotify();
    els.pyPath.value = state.settings.pythonPath || '';
    setPyMode(state.settings.pythonPath ? 'manual' : 'auto');
    els.pySaved.textContent = state.settings.pythonPath ? '目前：使用指定路徑' : '目前：自動偵測';
    renderPySources(p);
  } catch (err) {
    els.pySources.innerHTML = '';
    els.pySources.appendChild(el('div', 'tb-muted tb-small', `讀取失敗：${err.message}`));
  }
}

function setPyResult(kind, text) {
  els.pyResult.textContent = text;
  els.pyResult.className = `tb-field__hint${kind ? ` hub-py-result--${kind}` : ''}`;
}

// ---------- 一般：關閉 Hub 後工具繼續執行 ----------
function renderKeepTools() {
  const supported = !!(state.hub && Array.isArray(state.hub.features) && state.hub.features.includes('keep-tools'));
  $('keepTools').checked = state.settings?.keepTools === true;
  $('keepTools').disabled = !supported;
  $('keepTools').title = supported ? '' : RESTART_MSG;
}

$('keepTools').addEventListener('change', async (ev) => {
  const on = ev.target.checked;
  ev.target.disabled = true;
  try {
    state.settings = (await apiPost('/api/settings', { keepTools: on })).settings;
    const running = state.tools.some((t) => t.running && t.running.managed);
    toast('ok', (on ? '關閉 Hub 後，工具會繼續執行' : '關閉 Hub 時，工具會一起停止')
      + (on && running ? '。執行中的工具要先停止再啟動才會生效。' : ''));
  } catch (err) {
    toast('danger', `儲存失敗：${err.message}`, 7000);
  } finally {
    renderKeepTools();
  }
});

// ---------- 一般：用獨立視窗（Edge 應用程式模式）開啟 Hub ----------
function renderAppWindow() {
  const supported = hasFeature('app-window');
  $('appWindow').checked = supported && state.settings?.appWindow === true;
  $('appWindow').disabled = !supported;
  $('appWindow').title = supported ? '' : RESTART_MSG;
}

$('appWindow').addEventListener('change', async (ev) => {
  const on = ev.target.checked;
  ev.target.disabled = true;
  try {
    state.settings = (await apiPost('/api/settings', { appWindow: on })).settings;
    toast('ok', on ? '下次會用獨立視窗開啟 Hub' : '下次會用預設瀏覽器的分頁開啟 Hub');
  } catch (err) {
    toast('danger', `儲存失敗：${err.message}`, 7000);
  } finally {
    renderAppWindow();
  }
});

// ---------- 一般：開機自動啟動（「啟動」資料夾的捷徑） ----------
function renderAutoStart() {
  const supported = hasFeature('auto-start');
  $('autoStart').checked = supported && state.settings?.autoStart === true;
  $('autoStart').disabled = !supported;
  $('autoStart').title = supported ? '' : RESTART_MSG;
}

$('autoStart').addEventListener('change', async (ev) => {
  const on = ev.target.checked;
  ev.target.disabled = true;
  try {
    state.settings = (await apiPost('/api/settings', { autoStart: on })).settings;
    toast('ok', on ? '登入 Windows 後會在背景啟動 Hub' : '已關閉開機自動啟動');
  } catch (err) {
    toast('danger', `儲存失敗：${err.message}`, 7000);
  } finally {
    renderAutoStart();
    renderNotify();
  }
});

// ---------- 一般：工作完成或失敗時通知（由通知區圖示顯示） ----------
function renderNotify() {
  const supported = hasFeature('notify');
  $('notify').checked = supported && state.settings?.notify !== false;
  $('notify').disabled = !supported;
  $('notify').title = supported ? '' : RESTART_MSG;
}

$('notify').addEventListener('change', async (ev) => {
  const on = ev.target.checked;
  ev.target.disabled = true;
  try {
    state.settings = (await apiPost('/api/settings', { notify: on })).settings;
    toast('ok', on ? '工作完成或失敗時會通知' : '已關閉工作通知');
  } catch (err) {
    toast('danger', `儲存失敗：${err.message}`, 7000);
  } finally {
    renderNotify();
  }
});

// ---------- 進階：在側欄顯示「元件範例」 ----------
function renderShowKit() {
  const supported = !!(state.hub && Array.isArray(state.hub.features) && state.hub.features.includes('show-kit'));
  $('showKit').checked = state.settings?.showKit === true;
  $('showKit').disabled = !supported;
  $('showKit').title = supported ? '' : RESTART_MSG;
}

$('showKit').addEventListener('change', async (ev) => {
  ev.target.disabled = true;
  try {
    state.settings = (await apiPost('/api/settings', { showKit: ev.target.checked })).settings;
  } catch (err) {
    toast('danger', `儲存失敗：${err.message}`, 7000);
  } finally {
    renderShowKit();
    renderNav();
  }
});

async function checkPython() {
  const p = els.pyPath.value.trim();
  if (!p) { setPyResult('danger', '請先輸入路徑。'); els.pyPath.focus(); return; }
  els.pyCheck.classList.add('is-busy');
  try {
    const r = (await apiPost('/api/python/check', { path: p })).result;
    if (r.usable) setPyResult('ok', `可以使用：Python ${r.version}`);
    else setPyResult('danger', `不能使用：${r.message}`);
  } catch (err) {
    setPyResult('danger', `檢查失敗：${err.message}`);
  } finally {
    els.pyCheck.classList.remove('is-busy');
  }
}

async function savePython() {
  const manual = pyMode() === 'manual';
  const p = manual ? els.pyPath.value.trim() : '';
  if (manual && !p) { setPyResult('danger', '請先輸入路徑，或改選自動偵測。'); els.pyPath.focus(); return; }
  els.pySave.classList.add('is-busy');
  try {
    const r = await apiPost('/api/settings', { pythonPath: p });
    state.settings = r.settings;
    toast('ok', manual ? 'Python 路徑已儲存，下次啟動 Python 工具時生效' : '已改回自動偵測');
    await loadPython();
  } catch (err) {
    setPyResult('danger', err.message);
    toast('danger', `儲存失敗：${err.message}`, 7000);
  } finally {
    els.pySave.classList.remove('is-busy');
  }
}
els.pyCheck.addEventListener('click', checkPython);
els.pySave.addEventListener('click', savePython);
els.pyPath.addEventListener('keydown', (ev) => { if (ev.key === 'Enter') checkPython(); });

// ---------- 週期更新（分頁不可見時暫停） ----------
function startPolling() {
  if (state.hubClosed) return;
  if (state.pollTimer) clearInterval(state.pollTimer);
  state.pollTimer = setInterval(() => { if (!document.hidden) refresh(); }, 3000);
  if (!state.uptimeTimer) {
    state.uptimeTimer = setInterval(() => {
      if (!document.hidden && state.page === 'dash' && !state.hubClosed) renderDashSummary();
    }, 1000);
  }
}
document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh(); });


function openExternal(url) { window.open(url, '_blank', 'noopener,noreferrer'); }

let libraryFingerprint = '';
let editingLink = null;
let libraryDialogSession = 0;

function isCurrentLibraryDialog(session) {
  return $('libraryDialog').open && session === libraryDialogSession;
}

function libraryButton(label, action, primary = false) {
  const b = el('button', primary ? 'tb-btn tb-btn--primary' : 'tb-btn', label);
  b.type = 'button';
  b.addEventListener('click', action);
  return b;
}

function openLink(t) {
  if (!/^https?:\/\//i.test(t.url)) return;
  window.open(t.url, '_blank', 'noopener,noreferrer');
}

function renderLibrary() {
  renderUpdateAllButton();
  const rows = state.tools.map((t) => {
    const { id, name, source, hidden, version, held, desc, url, path, dataPath, icon, error, web, cli, installed, canUpdate, repo } = t;
    return { id, name, source, hidden, version, held, desc, url, path, dataPath, icon, error, web, cli, installed, canUpdate, repo, blocked: unsure(t) ? unsureText(t) : '' };
  });
  // 已安裝、可更新的官方工具：檢查有沒有新版（共用工具頁的快取），有就在列上顯示「更新」
  for (const t of state.tools) if (t.installed && t.canUpdate) ensureUpdateCheck(t);
  const offers = rows.map((t) => updateChecks.get(t.id)?.offer?.version || '');
  const fingerprint = JSON.stringify([state.loaded, rows, state.busy, offers, hasFeature('install-cancel')]);
  if (fingerprint === libraryFingerprint) return;
  libraryFingerprint = fingerprint;
  const list = $('libraryList');
  if (openMenu && list.contains(openMenu.button)) closeMoreMenu();   // 清單要重建，開著的「⋯」選單對應的按鈕會被換掉
  const focusKey = list.contains(document.activeElement) ? document.activeElement.dataset.focusKey : null;
  const fragment = document.createDocumentFragment();
  if (!state.loaded) fragment.append(el('p', 'tb-muted', '讀取中…'));
  const groups = [
    ['我的工具', rows.filter((t) => t.source !== 'catalog')],
    ['可安裝的官方工具', rows.filter((t) => t.source === 'catalog')],
  ];
  for (const [heading, tools] of groups) {
    if (!tools.length) continue;
    const section = el('section', 'hub-library-group');
    const title = el('h2', '', heading);
    if (tools[0].source === 'catalog' && tools.length > 1 && hasFeature('install-cancel')) {
      const head = el('div', 'hub-library-group__head');
      const many = libraryButton('安裝多個…', openInstallMany);
      many.dataset.focusKey = 'install-many';
      head.append(title, many);
      section.append(head);
    } else section.append(title);
    for (const t of tools) {
      const row = el('article', 'tb-card hub-library-row');
      const glyph = el('span', 'hub-library-icon');
      glyph.innerHTML = toolIconHtml(t, { size: 18, anim: 'pop' });
      glyph.setAttribute('aria-hidden', 'true');
      const info = el('div', 'hub-library-info');
      const category = { import: '本機匯入', link: '網站連結', catalog: '官方工具', managed: '官方工具', bundled: '本機工具' }[t.source];
      info.append(el('strong', '', t.name), el('div', 'tb-muted', [category, t.version && 'v' + t.version, t.held && '停在這一版'].filter(Boolean).join(' · ')));
      if (t.error && t.source !== 'catalog') info.append(el('div', 'hub-library-error', t.error));
      if (t.desc || t.path || t.url) info.append(el('div', 'tb-muted', [t.desc, t.path || t.url].filter(Boolean).join(' · ')));
      // 每列固定四格：[更新] [顯示在 Hub] [主要操作] [⋯ 更多]，上下對齊；用不到的格子留空
      const actions = el('div', 'hub-library-actions hub-library-actions--row');
      const slotUpdate = el('div', 'hub-lib-slot hub-lib-slot--update');
      const slotMain = el('div', 'hub-lib-slot hub-lib-slot--main');
      const slotToggle = el('div', 'hub-lib-slot hub-lib-slot--toggle');
      const slotMore = el('div', 'hub-lib-slot hub-lib-slot--more');
      const more = [];   // [label, iconName, action, danger]
      const offer = t.installed && t.canUpdate ? updateChecks.get(t.id)?.offer : null;
      if (offer) {
        const updating = state.busy[t.id] === 'update';
        const upd = el('button', 'tb-btn tb-btn--primary hub-lib-update');
        upd.type = 'button';
        upd.dataset.focusKey = t.id + ':update';
        upd.disabled = Boolean(state.busy[t.id] || t.blocked);
        upd.title = t.blocked;
        upd.classList.toggle('is-busy', updating);
        upd.innerHTML = icon('download');
        upd.append(document.createTextNode(updating ? '更新中…' : `更新 v${offer.version}`));
        upd.addEventListener('click', () => applyUpdate(state.tools.find((x) => x.id === t.id)));
        slotUpdate.append(upd);
        actions.classList.add('has-update');
      }
      if (t.source === 'catalog') {
        const install = libraryButton(state.busy[t.id] ? '處理中…' : '安裝', () => installTool(t), true);
        install.disabled = Boolean(state.busy[t.id]);
        install.dataset.focusKey = t.id + ':install';
        slotMain.append(install);
      } else {
        if (t.url) slotMain.append(libraryButton('開啟', () => openLink(t)));
        else if (t.installed && (t.web || t.cli) && !t.hidden) slotMain.append(libraryButton('開啟', () => select(t.id)));
        const label = el('label', 'tb-switch');
        const toggle = el('input');
        toggle.type = 'checkbox';
        toggle.role = 'switch';
        toggle.checked = !t.hidden;
        toggle.disabled = Boolean(state.busy[t.id]);
        toggle.dataset.focusKey = t.id + ':visibility';
        toggle.setAttribute('aria-label', '在 Hub 顯示 ' + t.name);
        toggle.addEventListener('change', () => setVisibility(t.id, toggle.checked));
        label.append(toggle, el('span', '', '顯示在 Hub'));
        slotToggle.append(label);
        if (t.url) more.push(['編輯', 'pencil', () => showLibraryDialog('link', t), false]);
        if (t.installed || t.url) more.unshift(['更換圖示', 'image', () => openIconDialog(t), false]);
        if (t.source === 'link' || t.source === 'import') {
          more.push(['移除', 'trash-2', async () => {
            if (await confirmDialog('移除 ' + t.name, '將這個項目從 Hub 移除。', { label: '移除', danger: true })) {
              await changeLibrary(t, { action: 'remove', id: t.id });
            }
          }, true]);
        }
      }
      // 官方工具：說明文件、回報問題、在 GitHub 查看（放在一般操作之後、刪除類操作之前）
      if (DOC_PAGES[t.id] && hasFeature('tool-versions')) more.push([t.installed ? '選擇版本…' : '選擇版本安裝…', 'layers', () => showNotes(state.tools.find((x) => x.id === t.id) || t), false]);
      if (t.installed && t.web && hasFeature('tool-log')) more.push(['啟動記錄', 'file-text', () => showToolLog(state.tools.find((x) => x.id === t.id) || t), false]);
      if (DOC_PAGES[t.id]) more.push(['說明文件', 'book-open', () => openExternal(DOCS_URL + DOC_PAGES[t.id]), false, true]);
      if (/^[A-Za-z0-9-]+\/[A-Za-z0-9._-]+$/.test(t.repo || '')) {
        more.push(['回報問題', 'bug', () => openExternal(`https://github.com/${t.repo}/issues/new`), false, true]);
        more.push(['在 GitHub 查看', 'github', () => openExternal(`https://github.com/${t.repo}`), false, true]);
      }
      if (t.source === 'managed') more.push(['解除安裝', 'circle-x', () => confirmToolCleanup(t, 'uninstall'), true, false, t.blocked]);
      if (t.dataPath) more.push(['清除資料', 'trash-2', () => confirmToolCleanup(t, 'clearData'), true, false, t.blocked]);
      if (more.length) slotMore.append(moreMenu(t, more));
      actions.append(slotUpdate, slotToggle, slotMain, slotMore);
      row.append(glyph, info, actions);
      section.append(row);
    }
    fragment.append(section);
  }
  list.replaceChildren(fragment);
  if (focusKey) Array.from(list.querySelectorAll('[data-focus-key]')).find((node) => node.dataset.focusKey === focusKey)?.focus();
}

// 「顯示在 Hub」：先在畫面上切換（側欄、總覽立即跟著變），背景送出；失敗才還原。
// 不經過 busy 狀態，開關不會先跳回原位再等 Hub 回應。
async function setVisibility(id, visible) {
  const t = state.tools.find((x) => x.id === id);
  if (!t) return;
  const before = t.hidden;
  t.hidden = !visible;
  renderAll();
  try {
    await apiPost('/api/tools/library', { action: 'visibility', id, hidden: !visible });
  } catch (err) {
    t.hidden = before;
    renderAll();
    toast('danger', err.message);
  }
}

// 「⋯」更多操作選單：點開／Esc／點外面關閉；危險項目紅色（執行前仍會確認）
let openMenu = null;
function closeMoreMenu() {
  if (!openMenu) return;
  openMenu.menu.remove();
  openMenu.button.setAttribute('aria-expanded', 'false');
  openMenu = null;
}
document.addEventListener('click', (ev) => { if (openMenu && !openMenu.menu.contains(ev.target) && ev.target !== openMenu.button && !openMenu.button.contains(ev.target)) closeMoreMenu(); });
document.addEventListener('keydown', (ev) => { if (ev.key === 'Escape' && openMenu) { const b = openMenu.button; closeMoreMenu(); b.focus(); } });
window.addEventListener('resize', closeMoreMenu);
window.addEventListener('blur', closeMoreMenu);   // 點到嵌入的工具畫面時，Hub 收不到 click
document.addEventListener('scroll', closeMoreMenu, true);

function moreMenu(t, items) {
  const b = el('button', 'tb-btn tb-btn--icon');
  b.type = 'button';
  b.title = '更多操作';
  b.setAttribute('aria-label', t.name + ' 的更多操作');
  b.setAttribute('aria-haspopup', 'menu');
  b.setAttribute('aria-expanded', 'false');
  b.dataset.focusKey = t.id + ':more';
  b.innerHTML = icon('ellipsis', { anim: 'pop' });
  b.addEventListener('click', (ev) => { ev.stopPropagation(); toggleMenu(b, items); });
  return b;
}

// items：[文字, 圖示, 動作, 是否危險, 是否開外部網站, 不能用的原因]，或自己做好的元素
function toggleMenu(b, items) {
  const wasMine = openMenu && openMenu.button === b;
  closeMoreMenu();
  if (wasMine) return;
  const menu = el('div', 'hub-menu');
  menu.setAttribute('role', 'menu');
  for (const item of items) {
    if (item instanceof Element) { menu.append(item); continue; }
    const [label, ic, action, danger, external, blocked] = item;
    const it = el('button', 'hub-menu__item' + (danger ? ' hub-menu__item--danger' : ''));
    it.type = 'button';
    if (blocked) { it.disabled = true; it.title = blocked; } else it.dataset.menuItem = '';
    it.setAttribute('role', 'menuitem');
    it.innerHTML = icon(ic, { anim: 'pop' });
    it.append(el('span', '', label));
    if (external) {   // 會開外部網站：右側加圖示，和側欄、關於一致
      const mark = el('span', 'hub-ext');
      mark.setAttribute('aria-hidden', 'true');
      mark.innerHTML = icon('external-link', { size: 13 });
      it.append(mark);
      it.title = '在新分頁開啟';
    }
    // 先把焦點還給開選單的按鈕：動作開了視窗，關閉後才回得來
    it.addEventListener('click', () => { closeMoreMenu(); b.focus(); action(); });
    menu.append(it);
  }
  // 鍵盤：方向鍵在選項間移動（循環），Home／End 到第一／最後一項
  menu.addEventListener('keydown', (e) => {
    if (e.key === 'Tab') { closeMoreMenu(); b.focus(); return; }   // 選單在頁面最後面：從按鈕的位置往前或往後移
    const list = [...menu.querySelectorAll('[data-menu-item]')];
    const i = list.indexOf(document.activeElement);
    const next = { ArrowDown: i + 1, ArrowRight: i + 1, ArrowUp: i - 1, ArrowLeft: i - 1, Home: 0, End: list.length - 1 }[e.key];
    if (next === undefined) return;
    e.preventDefault();
    list[(next + list.length) % list.length].focus();
  });
  document.body.append(menu);
  const r = b.getBoundingClientRect();
  const w = menu.offsetWidth, h = menu.offsetHeight;
  const left = Math.max(8, Math.min(r.right - w, innerWidth - w - 8));
  const top = (r.bottom + 6 + h > innerHeight - 8) ? r.top - h - 6 : r.bottom + 6;
  menu.style.left = left + 'px';
  menu.style.top = Math.max(8, top) + 'px';
  b.setAttribute('aria-expanded', 'true');
  openMenu = { menu, button: b };
  menu.querySelector('[data-menu-item]').focus();
}

async function changeLibrary(t, body) {
  if (state.busy[t.id]) return;
  state.busy[t.id] = 'library';
  renderAll();
  try {
    await apiPost('/api/tools/library', body);
    if (body.action === 'uninstall') toast('ok', t.name + ' 已解除安裝。');
    if (body.action === 'clearData') toast('ok', t.name + ' 的資料已清除。');
  }
  catch (err) { toast('danger', err.message); }
  finally { delete state.busy[t.id]; await refresh(); }
}

async function confirmToolCleanup(t, action) {
  const uninstall = action === 'uninstall';
  const label = uninstall ? '解除安裝' : '清除資料';
  const details = uninstall ? '會刪除 Hub 下載的程式版本，保留工具資料與共用 Python。'
    : ['請先關閉工具（包括獨立開啟的視窗）。', '會刪除此目錄內的設定、使用紀錄及儲存在其中的專案或備份：', t.dataPath].join('\n\n');
  if (await confirmDialog(label + ' ' + t.name, details, { label, danger: true })) {
    await changeLibrary(t, { action, id: t.id, confirm: true, path: t.dataPath });
  }
}

$('resetHubSettings').addEventListener('click', async () => {
  if (!await confirmDialog('重設 Hub 設定', '清除 Hub 的外觀、Python 路徑、匯入登記、網站連結與顯示設定。已安裝的程式與工具資料會保留。', { label: '重設', danger: true })) return;
  try {
    lookReady = false;   // 重新載入前不要把目前的外觀存回去
    clearTimeout(lookTimer);
    await apiPost('/api/settings/reset', { confirm: true });
    try {
      for (const key of ['tb.theme', 'tb.accent', 'tb.style', 'hub.bg', 'hub.bgStrength', 'hub.side', 'hub.setTab', 'hub.selected']) localStorage.removeItem(key);
    } catch (_) { /* Browser storage may be unavailable. */ }
    location.replace('?page=settings');
  } catch (error) { toast('danger', error.message); }
});

// ---------- 設定 → 更新：清理舊版檔案 ----------
// 先預覽（背景掃描、只讀），列出目前版、保留的舊版、可清理的版本與略過原因；
// 使用者確認後才清理，預設送到資源回收筒，勾「永久刪除」才直接刪除。後端在背景跑，這裡輪詢進度。
const cleanup = { plan: null, busy: false };
function fmtBytes(n) {
  n = Number(n) || 0;
  if (n < 1024) return n + ' B';
  const u = ['KB', 'MB', 'GB'];
  let i = -1;
  do { n /= 1024; i++; } while (n >= 1024 && i < u.length - 1);
  return (n >= 100 ? n.toFixed(0) : n.toFixed(1)) + ' ' + u[i];
}
function cleanupName(id) {
  if (id === 'dev-toolbox') return 'Hub 本體';
  const t = state.tools.find((x) => x.id === id);
  return (t && t.name) || id;
}
function cleanupItems(plan) {
  return (plan.products || []).flatMap((p) => (p.cleanable || []).map((c) => ({ id: p.id, version: c.version, bytes: c.bytes })));
}
function setCleanupBusy(busy) {
  cleanup.busy = busy;
  $('cleanupPreview').disabled = busy;
  $('cleanupBody').querySelectorAll('button, input').forEach((b) => { b.disabled = busy; });
}
function cleanupProgress(job, verb) {
  const body = $('cleanupBody');
  body.classList.remove('tb-hidden');
  let line = body.querySelector('.hub-cleanup__progress');
  if (!line) {
    body.replaceChildren();
    line = el('div', 'hub-cleanup__progress hub-install-progress');
    line.innerHTML = icon('loader');
    line.append(el('span'));
    body.append(line);
  }
  const n = job && job.total ? `（${job.done} / ${job.total}）` : '';
  line.lastElementChild.textContent = `${verb}${n}${job && job.label ? ' · ' + job.label : ''}`;
}
async function waitCleanup(verb) {
  for (;;) {
    const { job } = await apiGet('/api/cleanup/status');
    if (!job || job.state !== 'running') return job;
    cleanupProgress(job, verb);
    await new Promise((r) => setTimeout(r, 400));
  }
}
function cleanupRow(version, size, text, kind) {
  const row = el('div', 'hub-cleanup__row');
  row.append(el('span', 'hub-cleanup__ver', version), el('span', 'hub-cleanup__size', size || ''));
  const s = el('span', 'hub-cleanup__state' + (kind ? ' hub-cleanup__state--' + kind : ''), text);
  row.append(s);
  return row;
}
function renderCleanupPlan(plan) {
  cleanup.plan = plan;
  const body = $('cleanupBody');
  body.replaceChildren();
  body.classList.remove('tb-hidden');
  if (plan.note) body.append(el('p', 'hub-cleanup__note', plan.note));
  const items = cleanupItems(plan);
  const total = items.reduce((a, b) => a + (Number(b.bytes) || 0), 0);
  const products = plan.products || [];
  body.append(el('p', 'hub-cleanup__summary', items.length
    ? `可清理 ${items.length} 個版本，約 ${fmtBytes(total)}。`
    : products.length ? '目前沒有可清理的舊版。' : '更新資料夾裡沒有 Hub 下載的版本。'));
  for (const p of products) {
    const box = el('div', 'hub-cleanup__product');
    const head = el('div', 'hub-cleanup__head');
    head.append(el('strong', '', cleanupName(p.id)));
    const meta = [p.current ? '目前 v' + p.current.version : '', p.retained ? '保留 v' + p.retained.version : ''].filter(Boolean).join(' · ');
    if (meta) head.append(el('span', 'tb-muted tb-small', meta));
    box.append(head);
    if (p.note) box.append(el('div', 'hub-cleanup__note', p.note));
    if (p.current) box.append(cleanupRow('v' + p.current.version, fmtBytes(p.current.bytes), '目前版', 'keep'));
    if (p.retained) box.append(cleanupRow('v' + p.retained.version, fmtBytes(p.retained.bytes), '保留的舊版', 'keep'));
    for (const c of p.cleanable || []) box.append(cleanupRow('v' + c.version, fmtBytes(c.bytes), '可清理', 'clean'));
    for (const s of p.skipped || []) {
      const isVer = /^\d+\.\d+\.\d+$/.test(s.version);
      box.append(cleanupRow(isVer ? 'v' + s.version : s.version, s.bytes ? fmtBytes(s.bytes) : '', '略過：' + s.reason, 'skip'));
    }
    body.append(box);
  }
  const foot = el('div', 'hub-cleanup__foot');
  const perm = el('label', 'tb-check');
  const cb = el('input');
  cb.type = 'checkbox'; cb.id = 'cleanupPermanent';
  perm.append(cb, el('span', '', '永久刪除（不經過資源回收筒）'));
  const again = el('button', 'tb-btn', '重新預覽');
  again.type = 'button';
  again.addEventListener('click', previewCleanup);
  const run = el('button', 'tb-btn tb-btn--danger');
  run.type = 'button';
  run.innerHTML = icon('trash-2');
  run.append(document.createTextNode(items.length ? `清理 ${items.length} 個版本` : '清理'));
  run.disabled = !items.length;
  run.addEventListener('click', executeCleanup);
  foot.append(perm, el('span', 'hub-cleanup__spacer'), again, run);
  body.append(foot);
}
function renderCleanupResult(res) {
  const body = $('cleanupBody');
  body.replaceChildren();
  const list = res.items || [];
  const done = list.filter((x) => x.status === 'deleted');
  const freed = done.reduce((a, b) => a + (Number(b.bytes) || 0), 0);
  const where = res.permanent ? '已永久刪除' : '已移到資源回收筒';
  const rest = list.length - done.length;
  body.append(el('p', 'hub-cleanup__summary', done.length
    ? `${where} ${done.length} 個版本（${fmtBytes(freed)}）` + (rest ? `，${rest} 個沒有處理。` : '。')
    : `沒有清理任何版本，${rest} 個沒有處理。`));
  const box = el('div', 'hub-cleanup__product');
  for (const x of list) {
    const ok = x.status === 'deleted';
    box.append(cleanupRow(`${cleanupName(x.id)} v${x.version}`, ok ? fmtBytes(x.bytes) : '',
      ok ? where : (x.status === 'failed' ? '失敗：' : '略過：') + x.reason, ok ? 'done' : x.status === 'failed' ? 'fail' : 'skip'));
  }
  body.append(box);
  const foot = el('div', 'hub-cleanup__foot');
  const again = el('button', 'tb-btn', '重新預覽');
  again.type = 'button';
  again.addEventListener('click', previewCleanup);
  foot.append(el('span', 'hub-cleanup__spacer'), again);
  body.append(foot);
}
async function runCleanupJob(path, body, verb) {
  if (cleanup.busy) return null;
  setCleanupBusy(true);
  cleanupProgress(null, verb);
  try {
    try { await apiPost(path, body); }
    catch (error) { if (error.code !== 'CLEANUP_BUSY') throw error; toast('info', error.message); }
    const job = await waitCleanup(verb);
    if (!job) throw new Error('找不到清理工作。');
    if (job.state === 'failed') throw new Error(job.error || '清理失敗。');
    return job;
  } catch (error) {
    $('cleanupBody').replaceChildren(el('p', 'hub-cleanup__note', error.message));
    toast('danger', error.message);
    return null;
  } finally { setCleanupBusy(false); }
}
async function previewCleanup() {
  const job = await runCleanupJob('/api/cleanup/preview', {}, '掃描更新資料夾');
  if (job && job.kind === 'preview') renderCleanupPlan(job.result || {});
  else if (job) renderCleanupResult(job.result || {});
}
async function executeCleanup() {
  const items = cleanupItems(cleanup.plan || {});
  if (!items.length) return;
  const permanent = Boolean($('cleanupPermanent') && $('cleanupPermanent').checked);
  const total = fmtBytes(items.reduce((a, b) => a + (Number(b.bytes) || 0), 0));
  const text = permanent
    ? `會永久刪除 ${items.length} 個舊版（約 ${total}），無法從資源回收筒復原。`
    : `會把 ${items.length} 個舊版（約 ${total}）移到資源回收筒，需要時可以還原。`;
  if (!await confirmDialog('清理舊版檔案', text + '\n\n清理前會再檢查一次：正在使用或已變動的版本會略過。',
    { label: permanent ? '永久刪除' : '移到資源回收筒', danger: true })) return;
  const job = await runCleanupJob('/api/cleanup/execute',
    { confirm: true, permanent, items: items.map(({ id, version }) => ({ id, version })) }, '清理中');
  if (job) renderCleanupResult(job.result || {});
}
$('cleanupPreview').addEventListener('click', previewCleanup);

// 設定 → 關於：「查看授權條款」在 Hub 內開啟授權視窗（點背景或 Esc 也能關閉）
const licenseDialog = $('licenseDialog');
$('licenseOpen').addEventListener('click', () => licenseDialog.showModal());
$('licenseClose').addEventListener('click', () => licenseDialog.close());
licenseDialog.addEventListener('click', (ev) => { if (ev.target === licenseDialog) licenseDialog.close(); });

// 伺服器在 /api/health 回報 features；舊伺服器沒有這個欄位或缺少功能時，先在頁面上提示要重新啟動
const UI_FEATURES = ['cleanup', 'hub-update-status'];
function syncHubFeatures(h) {
  const have = Array.isArray(h && h.features) ? h.features : [];
  const missing = UI_FEATURES.filter((f) => !have.includes(f));
  $('hubRestartNote').classList.toggle('tb-hidden', !missing.length);
  renderKeepTools();
  renderShowKit();
  renderAppWindow();
  renderAutoStart();
  renderNotify();
}

async function installTool(t) {
  if (state.busy[t.id] || installBusy()) return;
  state.busy[t.id] = 'install';
  renderAll();
  try {
    const { update, message } = await apiPost('/api/tools/update/check', { id: t.id });
    if (!update) { toast('warn', message || '目前沒有相容的安裝套件。', 7000); return; }
    if (!await confirmDialog('安裝 ' + t.name, ['v' + update.version, packageDetails(update)].filter(Boolean).join(' · '),
      { label: '下載並安裝', icon: 'download', notes: update.notes, link: update.page ? { url: update.page } : null })) return;
    await downloadAndInstall(t.name, { id: t.id, version: update.version, restart: false });
    toast('ok', t.name + ' 已安裝。');
  } catch (err) { installFailed(t.name, '安裝', err); }
  finally { updateChecks.delete(t.id); delete state.busy[t.id]; await refresh(); }
}

function showLibraryDialog(mode, t = null) {
  libraryDialogSession += 1;
  editingLink = t;
  $('libraryForm').reset();
  $('libraryBrowse').disabled = $('librarySave').disabled = false;
  setBrowseWait(false);
  $('libraryTitle').textContent = mode === 'import' ? '匯入本機工具' : t ? '編輯網站連結' : '新增網站連結';
  $('importFields').hidden = mode !== 'import';
  $('linkFields').hidden = mode !== 'link';
  $('libraryPath').required = mode === 'import';
  $('libraryName').required = $('libraryUrl').required = mode === 'link';
  $('libraryName').value = t?.name || '';
  $('libraryUrl').value = t?.url || '';
  $('libraryDescription').value = t?.desc || '';
  $('libraryError').textContent = '';
  $('libraryDialog').showModal();
  $(mode === 'import' ? 'libraryPath' : 'libraryName').focus();
}

$('navManage').addEventListener('click', (ev) => {
  ev.preventDefault(); state.page = 'manage'; setUrl(); renderAll();
});
$('importTool').addEventListener('click', () => showLibraryDialog('import'));
$('addLink').addEventListener('click', () => showLibraryDialog('link'));
let browsing = false;
function cancelBrowse() {
  if (browsing) apiPost('/api/tools/folder/cancel', {}).catch(() => {});
}
function setBrowseWait(on, text) {
  $('libraryBrowseWait').hidden = !on;
  if (text) $('libraryBrowseWaitText').textContent = text;
}
$('libraryCancel').addEventListener('click', () => { cancelBrowse(); $('libraryDialog').close(); });
$('libraryDialog').addEventListener('close', () => { cancelBrowse(); setBrowseWait(false); });
$('libraryBrowseCancel').addEventListener('click', cancelBrowse);
$('libraryBrowse').addEventListener('click', async () => {
  const session = libraryDialogSession;
  const b = $('libraryBrowse');
  b.disabled = true;
  browsing = true;
  $('libraryError').textContent = '';
  setBrowseWait(true, '資料夾選擇視窗已開啟，請在該視窗選擇資料夾（可能在其他視窗後面）。');
  try {
    const { path } = await apiPost('/api/tools/folder', {});
    if (path && isCurrentLibraryDialog(session)) $('libraryPath').value = path;
  } catch (err) {
    if (isCurrentLibraryDialog(session)) $('libraryError').textContent = err.message;
  } finally {
    browsing = false;
    if (isCurrentLibraryDialog(session)) { b.disabled = false; setBrowseWait(false); }
  }
});
$('libraryForm').addEventListener('submit', async (ev) => {
  ev.preventDefault();
  const b = $('librarySave');
  if (b.disabled) return;
  const session = libraryDialogSession;
  const body = $('linkFields').hidden
    ? { action: 'import', path: $('libraryPath').value }
    : { action: 'link', id: editingLink?.id, name: $('libraryName').value, url: $('libraryUrl').value,
      description: $('libraryDescription').value, icon: editingLink?.icon || '' };
  b.disabled = true;
  $('libraryError').textContent = '';
  try {
    await apiPost('/api/tools/library', body);
    if (isCurrentLibraryDialog(session)) $('libraryDialog').close();
    await refresh();
  } catch (err) {
    if (isCurrentLibraryDialog(session)) $('libraryError').textContent = err.message;
  } finally {
    if (isCurrentLibraryDialog(session)) b.disabled = false;
  }
});

// ---------- 自訂圖示挑選器 ----------
// 圖示清單：ui-kit 與 Hub 額外圖示中適合當工具圖示的（排除箭頭、勾叉這類介面用圖示）
const ICON_SKIP = new Set(['chevron-up', 'chevron-down', 'chevron-right', 'x', 'check', 'circle-check', 'circle-x', 'loader', 'menu',
  'plus', 'eye', 'copy', 'save', 'refresh-cw', 'square', 'play', 'circle', 'circle-help', 'triangle-alert', 'info', 'search',
  'panel-left-close', 'panel-left-open', 'ellipsis', 'upload', 'power', 'trash-2', 'sun', 'moon', 'monitor', 'signature', 'user']);
// 中文搜尋關鍵字
const ICON_TAGS = {
  'database': '資料庫 db', 'cloud': '雲端', 'file-text': '文件 檔案', 'file-code': '程式碼 檔案', 'chart-bar': '圖表 統計 長條',
  'chart-line': '圖表 趨勢 折線', 'activity': '監控 心跳', 'mail': '郵件 信箱', 'calendar': '日曆 行事曆', 'clock': '時間 時鐘',
  'message-square': '聊天 訊息', 'users': '使用者 團隊 成員', 'video': '影片 視訊', 'video-play': '影片 youtube 播放', 'music': '音樂',
  'camera': '相機 照片', 'server': '伺服器 主機', 'cpu': '晶片 處理器 硬體', 'network': '網路 拓撲', 'wifi': '無線 網路',
  'printer': '印表機 列印', 'code': '程式碼 開發', 'bug': '除錯 錯誤', 'bot': '機器人 ai', 'wrench': '工具 維修 扳手',
  'puzzle': '外掛 拼圖', 'flask': '實驗 測試', 'rocket': '火箭 部署 發布', 'zap': '閃電 快速', 'house': '首頁 家', 'briefcase': '工作 公事包',
  'book-open': '書 文件 說明', 'notebook': '筆記', 'newspaper': '新聞', 'clipboard-list': '清單 待辦', 'archive': '封存 備份',
  'table': '表格 試算表', 'layout-grid': '格狀 看板', 'lock': '鎖 安全 密碼', 'map': '地圖', 'shopping-cart': '購物',
  'gamepad': '遊戲', 'palette': '調色盤 設計', 'star': '星號 收藏', 'heart': '愛心 喜歡', 'tag': '標籤', 'globe': '網站 地球 網路',
  'link': '連結', 'image': '圖片', 'smile': '表情', 'github': 'github 原始碼', 'layers': '圖層', 'gauge': '儀表 計量',
  'folder': '資料夾', 'folder-open': '資料夾', 'git-branch': 'git 分支', 'hard-drive': '硬碟 磁碟', 'package': '套件 包',
  'key': '金鑰 鑰匙', 'shield': '盾牌 安全', 'settings': '設定 齒輪', 'layout-dashboard': '儀表板 總覽', 'external-link': '外部連結',
  'download': '下載', 'bookmark': '書籤', 'history': '歷史 紀錄', 'terminal': '終端機 命令列',
};
const EMOJI_QUICK = ['🚀', '🛠️', '📦', '🧪', '🐞', '📊', '📁', '🔑', '🌐', '🤖', '⚡', '🔥', '⭐', '🎮', '🎬', '🎵', '📝', '📚', '💬', '🧩'];
let iconState = null;   // { tool, tab, choice: { kind, value, data } }

function iconChoices() {
  const names = new Set([...(window.TbIcons ? TbIcons.names : []), ...(window.HubIcons ? HubIcons.names : [])]);
  return [...names].filter((n) => !ICON_SKIP.has(n)).sort();
}

function renderIconPreview() {
  const c = iconState.choice;
  const box = $('iconPreview');
  if (!c) { box.innerHTML = toolIconHtml(iconState.tool, { size: 26 }); $('iconPreviewText').textContent = '目前的圖示'; return; }
  const fake = { ...iconState.tool, customIcon: null };
  if (c.kind === 'name') { box.innerHTML = icon(c.value, { size: 26 }); $('iconPreviewText').textContent = c.value; }
  else if (c.kind === 'emoji') { fake.customIcon = { kind: 'emoji', value: c.value }; box.innerHTML = toolIconHtml(fake, { size: 26 }); $('iconPreviewText').textContent = 'emoji'; }
  else if (c.kind === 'image') { box.innerHTML = ''; const img = el('img', 'hub-custom-icon'); img.src = c.preview; img.width = img.height = 26; img.alt = ''; box.append(img); $('iconPreviewText').textContent = c.fileName; }
  else if (c.kind === 'reset') { fake.customIcon = null; box.innerHTML = icon(toolIcon(fake), { size: 26 }); $('iconPreviewText').textContent = '預設圖示'; }
}

function renderIconGrid() {
  const q = $('iconSearch').value.trim().toLowerCase();
  const grid = $('iconGrid');
  grid.innerHTML = '';
  for (const n of iconChoices()) {
    if (q && !(n.includes(q) || (ICON_TAGS[n] || '').toLowerCase().includes(q))) continue;
    const b = el('button', 'hub-icon-cell');
    b.type = 'button';
    b.title = n + (ICON_TAGS[n] ? '｜' + ICON_TAGS[n] : '');
    b.setAttribute('role', 'option');
    b.setAttribute('aria-selected', String(iconState.choice?.kind === 'name' && iconState.choice.value === n));
    b.innerHTML = icon(n, { size: 20 });
    b.addEventListener('click', () => { iconState.choice = { kind: 'name', value: n }; renderIconPreview(); renderIconGrid(); });
    grid.append(b);
  }
  if (!grid.children.length) grid.append(el('div', 'tb-muted tb-small', '找不到符合的圖示。'));
}

function setIconTab(tab) {
  iconState.tab = tab;
  document.querySelectorAll('[data-icon-tab]').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.iconTab === tab)));
  document.querySelectorAll('[data-icon-pane]').forEach((p) => { p.hidden = p.dataset.iconPane !== tab; });
  $('iconSave').classList.toggle('tb-hidden', tab === 'favicon');
  if (tab === 'name') { renderIconGrid(); $('iconSearch').focus(); }
  if (tab === 'emoji') $('iconEmoji').focus();
}

function openIconDialog(t) {
  iconState = { tool: t, tab: 'name', choice: null };
  $('iconTitle').textContent = '更換圖示：' + t.name;
  $('iconError').textContent = '';
  $('iconSearch').value = '';
  $('iconEmoji').value = '';
  $('iconFile').value = '';
  $('iconTabFavicon').classList.toggle('tb-hidden', !t.url);
  const quick = $('iconEmojiQuick');
  quick.innerHTML = '';
  for (const e of EMOJI_QUICK) {
    const b = el('button', 'hub-icon-cell hub-icon-cell--emoji', e);
    b.type = 'button';
    b.addEventListener('click', () => { $('iconEmoji').value = e; iconState.choice = { kind: 'emoji', value: e }; renderIconPreview(); });
    quick.append(b);
  }
  renderIconPreview();
  $('iconDialog').showModal();
  setIconTab('name');
}

async function saveIcon(body) {
  $('iconError').textContent = '';
  $('iconSave').disabled = true;
  try {
    await apiPost('/api/tools/library', { action: 'icon', id: iconState.tool.id, ...body });
    $('iconDialog').close();
    toast('ok', '圖示已更新');
    libraryFingerprint = ''; state.dashFp = '';
    await refresh();
  } catch (err) {
    $('iconError').textContent = err.message;
  } finally {
    $('iconSave').disabled = false;
  }
}

document.querySelectorAll('[data-icon-tab]').forEach((b) => b.addEventListener('click', () => setIconTab(b.dataset.iconTab)));
$('iconSearch').addEventListener('input', renderIconGrid);
$('iconEmoji').addEventListener('input', () => {
  const v = $('iconEmoji').value.trim();
  iconState.choice = v ? { kind: 'emoji', value: v } : null;
  renderIconPreview();
});
$('iconFile').addEventListener('change', () => {
  const f = $('iconFile').files[0];
  $('iconError').textContent = '';
  if (!f) return;
  if (f.size > 262144) { $('iconError').textContent = '圖片必須小於 256 KB。'; $('iconFile').value = ''; return; }
  const reader = new FileReader();
  reader.onload = () => {
    const url = String(reader.result);
    iconState.choice = { kind: 'image', data: url.slice(url.indexOf(',') + 1), preview: url, fileName: f.name };
    renderIconPreview();
  };
  reader.readAsDataURL(f);
});
$('iconFetch').addEventListener('click', async () => {
  const b = $('iconFetch');
  b.classList.add('is-busy'); b.disabled = true;
  $('iconError').textContent = '';
  try {
    await apiPost('/api/tools/icon/favicon', { id: iconState.tool.id });
    $('iconDialog').close();
    toast('ok', '已抓取網站圖示');
    libraryFingerprint = ''; state.dashFp = '';
    await refresh();
  } catch (err) {
    $('iconError').textContent = err.message;
  } finally {
    b.classList.remove('is-busy'); b.disabled = false;
  }
});
$('iconReset').addEventListener('click', () => saveIcon({ kind: 'reset' }));
$('iconCancel').addEventListener('click', () => $('iconDialog').close());
$('iconSave').addEventListener('click', () => {
  const c = iconState.choice;
  if (!c) { $('iconError').textContent = '請先選擇一個圖示、輸入 emoji 或選擇圖片。'; return; }
  if (c.kind === 'name') saveIcon({ kind: 'name', value: c.value });
  else if (c.kind === 'emoji') saveIcon({ kind: 'emoji', value: c.value });
  else if (c.kind === 'image') saveIcon({ kind: 'image', data: c.data });
});

// ---------- 側欄最下面的 Hub 卡片：狀態、位址與選單 ----------
function renderHubCard() {
  const lost = state.failCount > 1;
  $('hubCardDot').className = `tb-dot tb-dot--${lost ? 'danger' : 'ok'}`;
  $('hubCardState').textContent = lost ? '連不上 Hub' : 'Hub 執行中';
}
async function copyHubUrl() {
  try { await navigator.clipboard.writeText(location.origin); toast('ok', '已複製 ' + location.origin); }
  catch (_) { toast('info', location.origin); }
}
const THEME_META = { light: ['sun', '淺色'], dark: ['moon', '深色'], system: ['laptop', '跟隨系統'] };
function syncMenuTheme() {
  const mode = TbTheme.get().mode;
  document.querySelectorAll('.hub-menu [data-theme-mode]').forEach((b) => b.setAttribute('aria-checked', String(b.dataset.themeMode === mode)));
}
// 主題直接在選單裡選，選完選單不關，可以馬上看效果
function menuThemeRow() {
  const row = el('div', 'hub-menu__theme');
  row.setAttribute('role', 'group');
  row.setAttribute('aria-label', '主題');
  row.innerHTML = icon('palette');
  const seg = el('div', 'tb-seg');
  for (const [mode, [ic, label]] of Object.entries(THEME_META)) {
    const b = el('button', 'tb-seg__btn');
    b.type = 'button';
    b.dataset.themeMode = mode;
    b.dataset.menuItem = '';
    b.setAttribute('role', 'menuitemradio');
    b.setAttribute('aria-label', label);
    b.title = label;
    b.innerHTML = icon(ic, { size: 15 });
    b.addEventListener('click', () => TbTheme.set(mode));
    seg.append(b);
  }
  row.append(el('span', '', '主題'), seg);
  return row;
}
$('hubCard').addEventListener('click', (ev) => {
  ev.stopPropagation();
  toggleMenu($('hubCard'), [
    menuThemeRow(),
    ['說明文件', 'book-open', () => openExternal(DOCS_URL), false, true],
    ['複製 Hub 網址', 'copy', copyHubUrl],
    ['關閉 HUB', 'power', shutdownHub, true],
  ]);
  syncMenuTheme();
});

// ---------- 綁定 ----------
els.navDash.addEventListener('click', (ev) => { ev.preventDefault(); openDash(); });
els.dashRefresh.addEventListener('click', () => refresh());
els.navSettings.addEventListener('click', (ev) => { ev.preventDefault(); openSettings(); });
els.phStart.addEventListener('click', () => startTool(state.selected));
els.btnStart.addEventListener('click', () => startTool(state.selected));
els.toolUpdate.addEventListener('click', () => applyUpdate(toolById(state.selected)));
els.hubUpdate.addEventListener('click', () => applyUpdate(hubUpdateTarget()));
els.btnStop.addEventListener('click', () => stopTool(state.selected));
els.btnReload.addEventListener('click', () => {
  // 工具 frame 與 Hub 跨來源，contentWindow.location.reload() 會拋 SecurityError；
  // 重新指派 src 屬性即使是同一 URL 也恆觸發重新導覽，跨來源安全。
  const rec = frames.get(state.selected);
  const t = toolById(state.selected);
  if (rec && t) loadFrame(t, rec);
});
els.btnPopout.addEventListener('click', () => {
  const t = toolById(state.selected);
  if (t && t.running) window.open(t.running.url, '_blank', 'noopener');
});

// ---------- 指令面板（Ctrl+K）：工具、頁面、風格、深淺色、啟動／停止 ----------
// 焦點在嵌入的工具畫面裡時，Ctrl+K 會被工具收走（跨來源，Hub 收不到）；先點一下 Hub 的側欄或工具列再按。
const palette = { items: [], shown: [], index: 0 };
function paletteItems() {
  const out = [];
  const add = (group, label, iconHtml, run, keys = '', hint = '') => out.push({ group, label, iconHtml, run, keys, hint });
  for (const t of visibleTools()) {
    const s = toolState(t);
    const hint = t.url ? '網站連結' : s === 'running' ? '執行中' : s === 'missing' ? '未安裝' : unsure(t) ? '無法確認' : startError(t) ? '啟動失敗' : s === 'stopped' && t.crash ? '意外結束' : updateOffer(t) ? `有新版 v${updateOffer(t).version}` : '未啟動';
    add('工具', t.name, toolIconHtml(t), () => (t.url ? openLink(t) : select(t.id)), `${t.id} ${t.desc || ''} tool 工具`, hint);
  }
  add('頁面', '總覽', icon('layout-dashboard'), openDash, 'dashboard home overview zonglan');
  add('頁面', '管理工具', icon('layers'), () => openPage('manage'), 'manage library install 安裝 匯入 連結');
  add('頁面', '說明文件', icon('book-open'), () => openExternal(DOCS_URL), 'docs help manual 說明 文件 網站');
  add('頁面', '元件範例', icon('palette'), () => openPage('kit'), 'kit ui-kit component demo 元件');
  const SET_NAMES = { general: ['一般', 'sliders-horizontal', 'general 開機 自動啟動 獨立視窗 分頁 關閉後繼續執行 通知 autostart startup window edge notify'],
    look: ['外觀', 'palette', 'appearance theme style 風格 強調色'], python: ['Python 直譯器', 'terminal', 'python venv'],
    update: ['更新', 'refresh-cw', 'update cleanup 清理 舊版 檔案'], advanced: ['進階', 'triangle-alert', 'advanced reset 重設 元件範例'], about: ['關於', 'info', 'about version license 版本 授權 hub 更新 新版 檢查更新 更新說明 update'] };
  for (const [k, [name, ic, keys]] of Object.entries(SET_NAMES)) add('頁面', `設定 › ${name}`, icon(ic), () => openSettings(k), `settings 設定 ${keys}`);
  for (const t of visibleTools()) {
    if (t.url || !t.installed || !(t.web || t.cli) || state.busy[t.id]) continue;
    if (toolState(t) === 'stopped') add('指令', `啟動 ${t.name}`, icon('play'), () => startTool(t.id), `start run ${t.id}`);
    if (toolState(t) === 'running') add('指令', `停止 ${t.name}`, icon('square'), () => stopTool(t.id), `stop ${t.id}`);
    if (updateOffer(t) && !unsure(t)) add('指令', `更新 ${t.name} 到 v${updateOffer(t).version}`, icon('download'), () => applyUpdate(t), `update ${t.id}`);
  }
  const cur = TbTheme.get();
  for (const k of TbTheme.styles) {
    add('風格', `風格：${LOOKS[k][0]}`, icon('palette'), () => TbTheme.setStyle(k), `style look theme ${k} ${LOOKS[k][1]}`, k === cur.style ? '目前' : '');
  }
  for (const [m, [ic, label]] of Object.entries(THEME_META)) {
    add('風格', `深淺色：${label}`, icon(ic), () => TbTheme.set(m), `mode theme dark light ${m}`, m === cur.mode ? '目前' : '');
  }
  add('指令', '回報 Hub 的問題', icon('bug'), () => openExternal(HUB_ISSUE_URL), 'issue bug report github 問題 回報');
  add('指令', '重新整理工具狀態', icon('refresh-cw'), () => refresh(), 'refresh reload');
  if (matchMedia('(min-width: 961px)').matches) {
    const collapsed = document.documentElement.dataset.hubSide === 'collapsed';
    add('指令', collapsed ? '展開側欄' : '收合側欄', icon(collapsed ? 'panel-left-open' : 'panel-left-close'), () => setSideCollapsed(!collapsed), 'sidebar side');
  }
  return out;
}
function paletteFilter(q) {
  const terms = q.toLowerCase().split(/\s+/).filter(Boolean);
  if (!terms.length) return palette.items.filter((it) => it.group !== '風格' || it.label.startsWith('風格：'));
  return palette.items.filter((it) => {
    const hay = `${it.label} ${it.keys} ${it.group}`.toLowerCase();
    return terms.every((w) => hay.includes(w));
  });
}
function renderPalette() {
  const list = $('paletteList');
  list.innerHTML = '';
  palette.shown = paletteFilter($('paletteInput').value);
  palette.index = Math.min(palette.index, Math.max(0, palette.shown.length - 1));
  if (!palette.shown.length) { list.appendChild(el('div', 'hub-palette__empty', '找不到符合的項目')); return; }
  let group = '';
  palette.shown.forEach((it, i) => {
    if (it.group !== group) { group = it.group; list.appendChild(el('div', 'hub-palette__group', group)); }
    const row = el('div', 'hub-palette__item');
    row.id = `pal-${i}`;
    row.setAttribute('role', 'option');
    row.setAttribute('aria-selected', String(i === palette.index));
    const ic = el('span', 'hub-palette__icon');
    ic.innerHTML = it.iconHtml;
    row.append(ic, el('span', 'hub-palette__label', it.label));
    if (it.hint) row.appendChild(el('span', 'hub-palette__hint', it.hint));
    row.addEventListener('mousemove', () => { if (palette.index !== i) { palette.index = i; markPalette(); } });
    row.addEventListener('click', () => runPalette(i));
    list.appendChild(row);
  });
  markPalette();
}
function markPalette() {
  const list = $('paletteList');
  list.querySelectorAll('.hub-palette__item').forEach((r) => r.setAttribute('aria-selected', String(r.id === `pal-${palette.index}`)));
  const cur = $(`pal-${palette.index}`);
  $('paletteInput').setAttribute('aria-activedescendant', cur ? cur.id : '');
  if (cur) cur.scrollIntoView({ block: 'nearest' });
}
function runPalette(i) {
  const it = palette.shown[i];
  if (!it) return;
  $('palette').close();
  it.run();
}
function openPalette() {
  const dlg = $('palette');
  if (dlg.open) { dlg.close(); return; }
  if (state.hubClosed) return;
  palette.items = paletteItems();
  palette.index = 0;
  $('paletteInput').value = '';
  renderPalette();
  dlg.showModal();
  $('paletteInput').focus();
}
$('paletteInput').addEventListener('input', () => { palette.index = 0; renderPalette(); });
$('paletteInput').addEventListener('keydown', (ev) => {
  const n = palette.shown.length;
  if (ev.key === 'ArrowDown' || ev.key === 'ArrowUp') {
    ev.preventDefault();
    if (n) { palette.index = (palette.index + (ev.key === 'ArrowDown' ? 1 : -1) + n) % n; markPalette(); }
  } else if (ev.key === 'Enter') {
    ev.preventDefault();
    runPalette(palette.index);
  }
});
$('palette').addEventListener('click', (ev) => { if (ev.target === $('palette')) $('palette').close(); });   // 點外面關閉
document.addEventListener('keydown', (ev) => {
  if ((ev.ctrlKey || ev.metaKey) && !ev.altKey && !ev.shiftKey && ev.key.toLowerCase() === 'k') {
    ev.preventDefault();
    if (!ev.repeat) openPalette();   // 按住不放時不要一直開關
  }
});
$('navSearch').addEventListener('click', openPalette);
$('navKit').addEventListener('click', (ev) => { ev.preventDefault(); openPage('kit'); });

// ---------- 啟動 ----------
// ---------- 側欄收合（寬螢幕；記住在 localStorage hub.side）與窄版橫向捲動提示 ----------
// 收合時沒有另外的展開鈕：點 Dev-Toolbox 的 logo 就展開（滑過時 logo 換成展開圖示）
function isSideCollapsed() {
  return document.documentElement.dataset.hubSide === 'collapsed' && matchMedia('(min-width: 961px)').matches;
}
// 收合／展開都點 logo：滑過時 logo 換成收合或展開的提示圖示（960px 以下本來就是圖示列，logo 不切換）
function syncSideToggle() {
  const collapsed = document.documentElement.dataset.hubSide === 'collapsed';
  const wide = matchMedia('(min-width: 961px)').matches;
  const logo = $('brandLogo');
  const label = !wide ? 'Dev-Toolbox' : collapsed ? '展開側欄' : '收合側欄';
  logo.title = label;
  logo.setAttribute('aria-label', label);
  logo.setAttribute('aria-pressed', String(wide && collapsed));
  logo.classList.toggle('is-toggle', wide);
  logo.querySelector('.hub-brand-logo__open').innerHTML = icon(collapsed ? 'panel-left-open' : 'panel-left-close', { size: 18 });
}
function setSideCollapsed(collapsed) {
  // 動畫期間（約 260ms）文字單行、主內容不出橫向捲軸
  const root = document.documentElement;
  root.classList.add('hub-side-anim');
  clearTimeout(setSideCollapsed.t);
  setSideCollapsed.t = setTimeout(() => root.classList.remove('hub-side-anim'), 320);
  if (collapsed) document.documentElement.dataset.hubSide = 'collapsed';
  else delete document.documentElement.dataset.hubSide;
  save('hub.side', collapsed ? 'collapsed' : 'expanded');
  saveLook();
  syncSideToggle();
  requestAnimationFrame(syncNavFade);
}
$('brandLogo').addEventListener('click', () => {
  if (matchMedia('(min-width: 961px)').matches) setSideCollapsed(document.documentElement.dataset.hubSide !== 'collapsed');
});
window.addEventListener('resize', syncSideToggle);
function syncSideFade() {
  const s = els.side;
  s.classList.toggle('can-left', s.scrollLeft > 2);
  s.classList.toggle('can-right', s.scrollLeft + s.clientWidth < s.scrollWidth - 2);
}
els.side.addEventListener('scroll', syncSideFade, { passive: true });
window.addEventListener('resize', syncSideFade);
new MutationObserver(syncSideFade).observe(els.nav, { childList: true });
// 工具清單（直向）：不顯示捲軸，用上下淡出提示還有內容（收合／圖示列時捲軸會把圖示擠歪）
function syncNavFade() {
  const n = els.nav;
  n.classList.toggle('can-up', n.scrollTop > 2);
  n.classList.toggle('can-down', n.scrollTop + n.clientHeight < n.scrollHeight - 2);
  // 下面還有幾個工具；把按鈕本身的高度算進去，全部放得下時才不會一直顯示又隱藏
  const more = $('navMore'), box = n.getBoundingClientRect();
  const fits = n.scrollHeight <= n.clientHeight + more.offsetHeight;
  const rest = fits ? 0 : [...n.children].filter((a) => a.getBoundingClientRect().bottom > box.bottom + 6).length;
  more.classList.toggle('tb-hidden', !rest);
  if (!rest) return;
  more.title = `還有 ${rest} 個工具`;
  more.setAttribute('aria-label', more.title);
  $('navMoreText').textContent = more.title;
  $('navMoreCount').textContent = `+${rest}`;
}
$('navMore').addEventListener('click', () => els.nav.scrollBy({ top: els.nav.clientHeight * 0.8, behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' }));
els.nav.addEventListener('scroll', syncNavFade, { passive: true });
window.addEventListener('resize', syncNavFade);
new MutationObserver(syncNavFade).observe(els.nav, { childList: true });

(async function init() {
  if (window.TbIcons) TbIcons.render(document);
  if (window.HubIcons) HubIcons.render(document);
  syncSideToggle();
  syncSideFade();
  syncNavFade();
  buildSwatches();
  buildLookCards();
  setSettingsTab(state.setTab);
  setKitTab('demo');
  syncThemeControls();
  renderAll();
  if (state.page === 'settings') { showSettingsTab(); loadPython(); }
  apiGet('/api/settings').then((s) => {
    state.settings = s.settings || state.settings;
    syncLook(s.settings);
    renderNav();
  }).catch(() => { /* 用預設值 */ });
  try {
    const h = await apiGet('/api/health');
    state.hub = h;
    els.hubVersion.textContent = `Hub v${h.version}`;
    els.hubInfo.textContent = `127.0.0.1:${h.port}`;
    syncHubFeatures(h);
  } catch (_) { /* 拿不到版本不影響使用 */ }
  await refresh();
  startPolling();
  resumeInstall();
})();
