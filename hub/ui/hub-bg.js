/* hub-bg.js — 0.5.x 的 17 種配色（data-hub-bg）：繪製前先套用，避免閃爍。
 * 0.6.0 起風格改由 ui-kit 4.0 的 data-style 決定（tb-theme.js，預設 lite＝液態玻璃・輕量）；
 * 只有風格選「經典」（classic）時才套舊配色：?bg= 參數 > localStorage hub.bg > graphite（石墨）。
 *   plain＝經典原色（不設 data-hub-bg 屬性）；其他值見 hub.css／tool-theme.css 的 data-hub-bg。 */
(function () {
  'use strict';
  var BG = ['graphite', 'warm', 'nord', 'contrast', 'black', 'liquid', 'glass', 'frost', 'metal', 'pearl',
    'glow', 'grid', 'dots', 'dusk', 'forest', 'mono', 'cyber'];
  var root = document.documentElement;
  root.dataset.hubStrength = 'bold';
  try {
    var q = new URLSearchParams(location.search);
    var look = q.get('style') || localStorage.getItem('tb.style') || 'lite';
    var v = q.get('bg') || localStorage.getItem('hub.bg') || 'graphite';
    if (look === 'classic' && BG.indexOf(v) >= 0) root.dataset.hubBg = v;
    // 側欄收合狀態（只在寬螢幕生效，見 hub.css 的 data-hub-side）
    if (localStorage.getItem('hub.side') === 'collapsed') root.dataset.hubSide = 'collapsed';
  } catch (e) {
    /* 無痕模式：tb-theme 用預設 lite，不套舊配色；側欄展開 */
  }
  // 圖示列（data-hub-rail）：寬螢幕手動收合，或 641–960px 自動變窄，兩者共用 hub.css 同一套收合樣式
  try {
    var wide = matchMedia('(min-width: 961px)');
    var mid = matchMedia('(min-width: 641px) and (max-width: 960px)');
    var syncRail = function () {
      var rail = (wide.matches && root.dataset.hubSide === 'collapsed') || mid.matches;
      if (rail) root.dataset.hubRail = ''; else delete root.dataset.hubRail;
    };
    syncRail();
    [wide, mid].forEach(function (m) {
      if (m.addEventListener) m.addEventListener('change', syncRail); else m.addListener(syncRail);
    });
    window.addEventListener('resize', syncRail);   // 有些環境（裝置模擬）不送 change 事件
    new MutationObserver(syncRail).observe(root, { attributes: true, attributeFilter: ['data-hub-side'] });
  } catch (e) { /* 舊瀏覽器：沿用 ui-kit 的窄版樣式 */ }
})();
