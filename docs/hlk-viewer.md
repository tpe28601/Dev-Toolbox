# HLK Viewer

不用開 HLK Studio 或 HLK Manager，也能看懂 `.hlkx` 結果檔：列出每個測試項的 PASS／FAIL、預覽 log，並匯出報表。主要用網頁版，舊的桌面版（Tkinter）也還能用。

<Shot file="hlk-viewer/results-1.png" alt="HLK Viewer 的測試結果清單" />

## 做什麼

| 功能 | 說明 |
| --- | --- |
| 結果清單 | 列出 `.hlk`、`.hlkx` 的所有測試項，上方統計數字點一下就篩選，也可以搜尋、依機器篩選和排序 |
| log 預覽與轉檔 | 把 `Te.wtl` 轉成和 HLK Manager 相同形式的 Complete Report `.htm` |
| 批次匯出 | 一次匯出多個測試項的 log，附 `index.html` 索引 |
| Excel 報表 | 把目前篩選後的清單匯出成 `.xlsx`，不需要安裝 Excel 套件 |
| `.hlkp` 專案檔 | 只有網頁版支援，分成執行紀錄、錯誤、Log 串流三個分頁 |
| 單一 `.wtl` | 不在封裝裡的 `.wtl` 也能直接開啟或轉檔 |

只讀取結果檔，不會修改它。匯出一律在你選的位置底下建新資料夾「檔名_日期-時間」，不會覆蓋原有檔案。

## 安裝與啟動

- **透過 Hub**：在「管理工具」安裝，從側欄啟動，畫面會嵌在 Hub 裡。
- **單獨使用**：到 [Releases](https://github.com/tpe28601/hlk-viewer/releases/latest) 下載 ZIP，解壓後執行：

| 想做的事 | 執行 |
| --- | --- |
| 開網頁版（自動開瀏覽器） | `Run-HLK-Viewer.bat`，關掉它的視窗就停止 |
| 直接開某個檔案 | 把 `.hlkx`／`.hlkp`／`.wtl` 拖到 `Run-HLK-Viewer.bat` 上 |
| 開舊的桌面版 | `powershell -File Launch-HLK.ps1 -Gui` |
| 只啟動網頁服務 | `powershell -File HLK-Web.ps1`，再開視窗上印的網址，預設 `http://127.0.0.1:8780` |

完整版自帶 Python。輕量版和原始碼需要 Python 3，只用標準函式庫。不需要安裝 HLK Studio。

找 Python 的順序：`%DEVTOOLBOX_PYTHON%`、工具資料夾的 `.venv`、`py` 或 `pyw`、`PATH` 上的 `python`。Microsoft Store 的捷徑會略過。

## 畫面導覽

| 區域 | 內容 |
| --- | --- |
| 頁首 | 目前開的檔案（點一下換檔）、「開啟…」、⋯ 選單（最近開過、重新讀取、關閉檔案、清除暫存） |
| 還沒開檔 | 拖放區、輸入路徑、最近開過的檔案 |
| 統計數字 | 測試項、PASS（通過率）、FAIL、未執行、Log 數；點一下就篩選 |
| 清單 | 狀態標籤、搜尋、機器篩選、排序和勾選；勾選後下方出現「N 項已選」 |
| 右側細節 | 選取測試項的機器、時間、功能，和它的所有 Log（預覽或下載） |
| `.hlkp` 分頁 | 執行紀錄、錯誤、Log 串流 |

## 常用操作

### 找出沒通過的測試

1. 開啟 `.hlkx`（拖進來、輸入路徑，或從「最近開過」點）。
2. 點上方的 FAIL 數字，清單只剩 FAIL。開檔時右邊已經選好第一個 FAIL。
3. 按「預覽 Te.wtl」，或雙擊測試項。預覽視窗可以用 ← → 切換同一個測試項的其他 Log，也可以新分頁開啟或下載 `.htm`。

<Shot file="hlk-viewer/log-1.png" alt="預覽 Te.wtl 的 Complete Report" />

### 匯出

- **匯出 Log…**：選範圍（已選的測試項、目前清單、只有 FAIL）和內容（每個測試項的 `Te.wtl`，或所有 Log，可依類型篩選），對話框會先告訴你會匯出幾份。一次最多 2000 份。
- 匯出時右下角顯示進度，可以按「取消」；完成後按「開啟索引」看 `index.html`。
- **匯出 Excel**：匯出目前篩選和排序後的清單。例如先篩出 FAIL 再匯出，就是 FAIL 清單。

<Shot file="hlk-viewer/export-1.png" alt="匯出 Log 對話框" />

### 看 `.hlkp` 專案檔

專案檔只帶執行紀錄和錯誤，逐項 Log 存在 HLK Controller 上。「錯誤」分頁可以搜尋訊息，右邊顯示全文並可以複製。

<Shot file="hlk-viewer/project-1.png" alt=".hlkp 專案檔的錯誤分頁" />

### 使用桌面版

- 用 `Launch-HLK.ps1 -Gui` 開啟。不支援 `.hlkp`。
- 雙擊測試項（或選取後按 Enter）→ 匯出視窗已勾好該項的 `Te.wtl` → 「轉換成 .htm 並匯出…」→ 選位置（會在底下建新資料夾）。
- 「Log」功能表：批次多選（全選、只選 FAIL、只選 PASS），或「選擇所有類型 Log 匯出…」。
- 「Log → 獨立 .wtl 轉單頁 .htm…」：轉單一 `.wtl`。
- 「報表 → 匯出測試項結果 Excel…」：依目前的篩選條件產生 `.xlsx`。

第一次開某個結果檔時，會把封裝內的測試資料庫解到暫存資料夾（可能上百 MB），之後同一個檔案會很快開啟。暫存只留最近開過的 5 個檔案。

## 設定說明

### 資料存放位置

```text
%LOCALAPPDATA%\DevToolbox\hlk-viewer\
├─ exports\<檔名_日期-時間>\   Web 版預設的匯出位置（可在對話框改）
├─ reports\<日期>\            Web 版匯出的 Excel 報表
├─ uploads\                   拖進來的檔案副本（換檔或關閉時刪除）
└─ recent.json                「最近開過」清單
%TEMP%\HLK_Viewer_Cache\   解出的測試資料庫快取（只留最近 5 個檔案，⋯ 選單可以清除）
```

位置的優先順序：`-DataDir`／`--data-dir`，其次是 `%DEVTOOLBOX_DATA%\hlk-viewer`，最後才是上面的預設位置。

### 網頁伺服器參數

```powershell
.\HLK-Web.ps1 [-Port 8780] [-DataDir <路徑>] [-ParentPid <pid>] [-HubOrigin <url>]
# 或直接呼叫 Python
py hlk_web.py [--port 8780] [--open-browser] [--open <檔案>] [--data-dir <路徑>] [--parent-pid <pid>] [--hub-origin <url>]
```

| 參數（PowerShell／Python） | 說明 |
|---|---|
| `-Port`／`--port` | 指定 port；有指定時只試這一個。沒指定時從 8780 往上找可用的 port |
| `--open-browser` | 啟動後自動開瀏覽器（只有直接呼叫 Python 時可用） |
| `--open` | 啟動後直接開這個檔案 |
| `-DataDir`／`--data-dir` | 資料夾位置（見〈資料存放位置〉） |
| `-ParentPid`／`--parent-pid` | 父行程（例如 Dev-Toolbox Hub）結束時，自動關閉 |
| `-HubOrigin`／`--hub-origin` | Hub 的實際網址，允許它嵌入本頁 |

啟動成功時，stdout 第一行會印出 `READY http://127.0.0.1:<port>`。

安全設計：

- 只綁定 `127.0.0.1`，不對外開放。
- 檢查 `Host`、`Origin` 與 `X-Toolbox-Request` 標頭，其他網站的網頁無法替你開檔或匯出。
- Log 預覽頁使用嚴格的 CSP（不執行任何腳本），結果檔裡的內容不會在瀏覽器裡執行。
- 上傳只接受 `.hlk`／`.hlkx`／`.hlkp`／`.wtl`，檔名會先清理；Windows 保留名稱（`CON`、`NUL`…）自動加前綴。
- 同一時間只會有一個載入或匯出工作，重複送出會回 `409 BUSY`。

## CLI

```powershell
py hlk_cli.py --cli-export-all       "result.hlkx" "C:\out"   # 所有測試項的 Te.wtl → .htm
py hlk_cli.py --cli-export-all-logs  "result.hlkx" "C:\out"   # 所有類型的 Log
```

也可以透過 `Launch-HLK.ps1` 傳入同樣的參數，不需要 Tkinter。輸出資料夾不存在或是空的就直接用；裡面已經有檔案時，會在底下建「檔名_日期-時間」新資料夾。

| 結束碼 | 意思 |
| --- | --- |
| 0 | 全部匯出成功 |
| 1 | 有部分 Log 失敗（失敗的列在 stderr 和索引頁） |
| 2 | 參數錯誤、檔案開不了，或給的是 `.hlkp` |

## 已知限制

- `.hlkp` 只有 Web 版支援，而且沒有逐項 Log（Log 在 HLK Controller 上）。
- 單獨開的 `.wtl` 沒有 test config 的脈絡，Report Summary 只會列出 WTL 本身的資訊。
- 狀態碼對應：0＝未執行、1＝PASS、2＝FAIL（已和封裝內的 TestRollup 交叉驗證）。
- Web 版單一 `.wtl` 預覽會整份讀進記憶體，非常大的檔案（超過 512 MB）請改用桌面版轉檔。
- `.hlkp` 的執行紀錄超過 20,000 筆、錯誤超過 5,000 筆時，清單只列最新的，統計數字仍是全部。

## 疑難排解

| 狀況 | 處理 |
|---|---|
| 啟動時說找不到 Python | 安裝 Python 3，或設定 `%DEVTOOLBOX_PYTHON%` 指向 `python.exe`；Microsoft Store 的 `python` 假捷徑不算 |
| 瀏覽器連不上 | 確認啟動視窗還開著，並看視窗上印的實際 port |
| 第一次開檔很慢 | 正常現象：要先把封裝內的資料庫解到 `%TEMP%\HLK_Viewer_Cache`，之後同一個檔案會很快 |
| 拖曳的檔案找不到原始路徑 | 瀏覽器拿不到完整路徑，所以是複製一份到 `uploads\`，也不會記到「最近開過」；要記住路徑，請改用「開啟…」或輸入路徑 |
| 開檔失敗 | 右下角會說明原因，原本開著的檔案會保留 |
| `.hlkp` 沒有逐項 Log | 專案檔的 Log 存在 HLK Controller 上，請改用從 HLK Studio 匯出的 `.hlkx` |
| 介面更新後沒變 | 按 `Ctrl+F5` 強制重新整理 |

## 開發

```text
hlk_viewer.pyw        舊的桌面 GUI（tkinter）
hlk_cli.py            命令列匯出（不需要 tkinter）
hlk_web.py            Web 伺服器（標準函式庫，只綁 127.0.0.1）
hlk_core.py           .hlk/.hlkx/.hlkp 解析（ZIP + SQLite + telemetry）
hlk_wtl.py            .wtl → HLK 風格 .htm 轉換與匯出
hlk_xlsx.py           結果清單 → .xlsx（標準函式庫）
HLK-Web.ps1           Web 啟動入口（找 Python 後轉呼 hlk_web.py）
Launch-HLK.ps1        啟動入口（預設網頁版、-Gui 桌面版、命令列匯出）
cli-kit.ps1           CLI 樣式（Dev-Toolbox 同步的複本）
ui\                   Web 前端（ui-kit 4.0）
tests\make_fixture.py 產生最小測試樣本（.hlkx／.hlkp／.wtl）
tests\test_hlk.py     單元與 API 測試
tool.json             Dev-Toolbox 工具描述檔
```

### 測試樣本

`tests\make_fixture.py` 會產生三個最小的樣本檔，涵蓋 PASS／FAIL／未執行、Run Test 與 Deployment 雙 `Te.wtl`、二進位 Log 等邊界情況，機器名稱都是假名（`PLATA-H-01`、`PLATB-H-02`）：

```powershell
py -3 tests\make_fixture.py
py -3 -m unittest discover -s tests -v   # 測試會自己產生樣本到暫存資料夾
```

| 檔案 | 內容 |
|---|---|
| `tests\sample.hlkx` | 結果封裝（4 個測試項、8 個 Log） |
| `tests\sample.hlkp` | 專案檔（執行紀錄、錯誤、Log 串流 chunk） |
| `tests\sample.wtl` | 單一 `.wtl`（單檔預覽與轉檔用） |

產出的 `tests\sample.*` 已被 `.gitignore` 排除，不會進版控。

## 版本紀錄

見 [CHANGELOG](https://github.com/tpe28601/hlk-viewer/blob/main/CHANGELOG.md)。
