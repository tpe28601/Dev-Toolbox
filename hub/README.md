# hub/

Dev-Toolbox Hub：本機工具主控台（只綁 127.0.0.1）。

- `Hub-Tray.ps1`：通知區圖示，由 `hub.ps1 web` 以隱藏視窗啟動，再由它啟動 `Hub-Web.ps1`。Hub 可以用時寫入 `hub.json`（url、pid），正常關閉時刪除；檔案還在但行程不在就是意外結束。啟動記錄在 `jobs\hub-run-*`。
- `Tool-Install.ps1`：在背景安裝、更新與切換工具版本，Hub 照常回應；由 `Hub-Web.ps1` 載入。
- `Tool-Jobs.ps1`：讀取 Build Runner、Code Flow、Git Ref Manager 進行中的工作；由 `Hub-Web.ps1` 在背景每 3 秒查一次。
- `Hub-Window.ps1`：開啟、找到與關閉 Edge 獨立視窗。
- `hub.ps1`：CLI／互動選單（`list`、`doctor`、`run`、`web`、`serve`；`serve` 在目前的視窗執行）。上層 `Run-Hub.bat` 進入。
- `Hub-Web.ps1`：Web 主控台（HttpListener，port 8700 起自動找）。純 PowerShell，規格見
  `spec/TOOL-SPEC.md`。啟動時若偵測到既有 Hub 實例，會直接開瀏覽器連舊實例並結束
  （除錯要硬開第二實例加 `-Force`）。`-OpenBrowser` 預設用 Edge 的 `--app` 開獨立視窗，
  設定的 `appWindow` 關閉或找不到 Edge 時用預設瀏覽器。
- `ui/`：前端（ui-kit 4.0，預設風格「液態玻璃・輕量」）。

## 頁面

- **總覽**（預設首頁，`?page=dash`）：上方 4 個指標（執行中的工具、可以更新、今天的工作、今天失敗）；
  工具卡左邊是名稱與一行說明（未啟動時是用途，執行中是網址與版本，失敗時是原因）、右邊是狀態，開啟／啟動、停止、更新按鈕常駐；下方「最近的工作」最上面是進行中的工作，接著是依日期分組的時間線。
- **工具頁**（`?tool=<id>`）：工具列顯示「工具 › 名稱」、狀態、版本與 port；執行中以 iframe 嵌入工具畫面
  （keep-alive，切頁不重建），並經 postMessage 同步深淺色、強調色與風格；停止中顯示工具資訊卡。
- **設定**（`?page=settings&tab=general|look|python|update|advanced|about`）：左側選單分成一般、外觀、Python 直譯器、
  更新、進階、關於。外觀有 12 種風格預覽卡（ui-kit 4.0 的 `data-style`；選「經典」才會出現 0.5.x 的
  17 種配色，`?bg=` 可預覽）。風格會同步到嵌入的工具；還沒升到 ui-kit 4.0 的工具改用最接近的舊配色。
- **元件範例**（`?page=kit`）：嵌入 `ui-kit/demo/demo.html`（`/kit-demo/`，跟著 Hub 的風格），
  另一個分頁列出 Hub 與各工具 `ui/ui-kit.css` 的版本。
- **指令面板**：任何頁面按 Ctrl+K（或側欄的「搜尋…」）搜尋工具、跳到頁面、切換風格與深淺色、啟動／停止工具。
  焦點在嵌入的工具畫面裡也能用：由工具的 `tb-theme.js` 轉給 Hub；還沒更新的工具、工具自己用掉 Ctrl+K，或全螢幕時不會打開。
- 風格選「深色專業」時，底部有狀態列（Hub 位址、執行中的工具、進行中的更新）。

- **管理工具**（`?page=manage`）：安裝官方工具、匯入本機工具資料夾、新增網站連結，以及設定項目是否顯示在總覽和側邊欄。匯入官方工具後，Hub 和工具自己的啟動檔共用其更新版本。

## 通知與啟動記錄

- 工作完成或失敗、工具意外結束時，Hub 寫入 `hub-events.json`（最近 20 筆），通知區圖示讀到後顯示通知；點通知會打開該工具。
- 10 秒內就成功的工作和使用者停止的工作不通知。設定 › 一般的「工作完成或失敗時通知」（`notify`）可關閉工作通知；工具意外結束一律通知。
- 「意外結束」是指由 Hub 啟動的工具自己結束，且結束代碼不是 0；由 Hub 停止或正在切換版本時不算。
- 「啟動失敗」是指從 Hub 啟動工具時沒有成功。總覽、側欄和工具頁會一直顯示原因，直到再次啟動、裝好其他版本，或在 Hub 外成功執行過；重新整理頁面不會消失，重新啟動 Hub 會。
- 「查看記錄」顯示工具最近一次啟動的輸出（`jobs\` 的 `.out`、`.err`，各取最後 200 KB）。

## API（皆只對本機 origin 開放）

- `GET /api/health`（含 `uiKit` 版本、`features`）、`GET /api/info`、`GET /api/tools`（每個工具含 `uiKit`）、`GET /api/settings`、`GET /api/python`
- `GET /api/tools` 的 `jobs` 是進行中的工作（`null` 表示這個工具不回報），`crash` 是意外結束的時間與代碼，`startError` 是上次啟動失敗的時間、原因（輸出只取最後幾行），以及有沒有啟動記錄（`log`）
- `GET /api/tools/log?id=<id>`（最近一次啟動的輸出）、`POST /api/focus`（`tool`，讓開著的頁面切到該工具）
- `GET /api/tools` 的 `jobsInfo`：`status` 是 `ok`、`retry`（剛查不到，重試中）、`stale`（資料已過期）、`unknown`（還沒查到過）；`at` 是最後查到的時間
- `POST /api/tools/jobs/refresh`（馬上重查所有工具的工作，查完才回應；停止、更新、關閉 Hub 前用）
- `POST /api/tools/start`、`POST /api/tools/stop`（需 `X-Toolbox-Request: 1` + JSON）
- `POST /api/tools/update/check`（`id`；`list: true` 回傳各版的更新說明與能不能安裝）、`POST /api/tools/update/pick`（`id`、`version`，選定一個版本）、`POST /api/tools/update/apply`（`id`、`version`、`restart`；安裝選定的版本時帶 `pick: true`；工具執行中時，`jobs` 是使用者確認可以中斷的工作 id，`jobsUnknown: true` 表示確認時就查不到狀態。停止前重查到其他工作時不更新）
- `POST /api/tools/update/all`（`items: [{ id, version }]`，依序安裝或更新多個工具）、`GET /api/tools/update/progress`（`job` 是目前的安裝，`canCancel` 表示還能不能取消；`queue` 是清單的各列狀態）
- `POST /api/tools/update/cancel`（`work` 是 `job.id` 或 `queue.id`）：取消安裝。開始替換檔案後回 `CANNOT_CANCEL`；清單則是把目前這一個做完，後面的不再安裝
- `POST /api/tools/library`（安裝清單的匯入、連結及顯示設定）、`POST /api/tools/folder`（選取本機資料夾）
- `POST /api/settings`、`POST /api/python/check`、`POST /api/shutdown`
- `POST /api/cleanup/preview`、`POST /api/cleanup/execute`（`confirm`、`permanent`、`items: [{ id, version }]`）、`GET /api/cleanup/status`（背景執行，回傳進度與結果）

資料夾：`%LOCALAPPDATA%\DevToolbox\dev-toolbox-hub`（`settings.json`、啟動工具 stdout/stderr 於 `jobs\`）。

## 工具更新

開啟工具頁會自動檢查該工具的公開 Releases，支援 Agents Cfg Manager、Build Runner、Git Ref Manager、Key Manager、HLK Viewer 和 Script Editor。有相容的正式版才會顯示「下載更新」。確認後才會下載。若工具由 Hub 啟動，Hub 會在套件驗證完成後停止工具、切換版本並重啟。新版啟動檢查失敗時會切回原本版本。在 Hub 外啟動的 Web 服務須先手動關閉。

「管理工具」的「全部更新」列出有新版的工具，選好後由 Hub 在背景一個一個安裝，關掉視窗也會做完。每個工具停止前都會重查一次工作狀態：有工作在進行、查不到狀態或在 Hub 外啟動的工具會跳過；某個工具失敗時改回原本的版本，再繼續下一個。Hub 自己的更新不包含在內。「安裝多個」用同一份清單安裝還沒裝過的官方工具。

安裝和更新的進度顯示在每一頁上方，期間 Hub 照常能用。開始停止工具、替換檔案之前都可以取消，暫存檔會清掉，原本的版本不變。

Hub 和 `Run-Hub.bat` 使用原啟動資料夾底下的 `updates\`。由 Hub 管理的工具共用此位置；獨立工具使用自己的 `updates\`。搬移或複製整個資料夾即可帶走目前的程式版本，複製後兩份會各自更新。

Hub 的設定、自訂連結、圖示、匯入清單和工具資料仍在使用者的資料目錄。Hub 以 `.dev-toolbox-id` 在同一帳號內找回原有的清單和圖示。請保留它以便在原帳號延續設定。

從舊版升級後，請先從原位置重開一次 Hub。程式會複製已啟用的版本及其共用 Python 到 `updates\`，保留本機舊目錄。無法寫入、仍在更新或遷移失敗時，會繼續使用舊更新位置。Git checkout 請先更新原資料夾的程式碼。舊版獨立工具的原始啟動程式仍查找舊位置時，從新版 ZIP 將 `Standalone-Update.ps1` 和 `Tool-Updates.ps1` 更新到原工具目錄，再啟動一次完成遷移。

### 選版本安裝與退回舊版

管理工具「⋯」選單的「選擇版本」可以選任何一個有安裝套件的正式版。本機已有的版本直接切換，不重新下載；選工具資料夾內附的版本時只移除 `active.txt`。

- 選了比最新版（或內附版）舊的版本，`updates\<id>\pinned.txt` 會記下版本，和 `active.txt` 相同時才有效。Hub 會停在這一版、不提醒更新，即使它比內附版舊也照用。工具自己的啟動檔不讀 `pinned.txt`，仍會開內附版。
- 工具在執行時先請它自己關閉，再切換並重啟；沒有自己關閉就不切換，啟動檢查失敗會改回原本的版本。
- 資料格式升級過、舊版打不開的界線寫在 `Tool-Updates.ps1` 的 `$script:ToolDataFloor`，越過界線後不能再裝更早的版本。工具下次有這類改動時要在這裡加一筆。

### 清理舊版檔案

設定頁「更新 → 清理舊版檔案」先預覽（只讀）更新目錄裡的版本：每個工具（含 Hub 本體）保留目前版（`active.txt`）與一個保留的舊版，更早且套件有效的版本才列為可清理，並顯示大小與略過原因。確認後才清理，預設移到資源回收筒，勾「永久刪除」才直接刪除。

- 略過：連結（junction）或內含連結的資料夾、不明檔案與資料夾、安裝暫存、`tool.json` 不符、比目前版新的版本、版本指標缺失或損毀的整個工具，以及有程序的執行檔或命令列指向該資料夾的版本。
- 清理時每個工具先取得 `update.lock`（更新進行中就略過），重新判斷一次，再暫時改名確認沒有檔案被開啟，才刪除。
- 掃描與刪除在背景執行，Hub 照常回應；邏輯在 `Tool-Cleanup.ps1`。

### 發布可更新的 ZIP

1. 在工具自己的 repo 發布正式 Release，tag 用 `vX.Y.Z`，套件根目錄的 `tool.json` 版號用 `X.Y.Z`。Release 說明會顯示在 Hub 的確認視窗。
2. 上傳自備 ZIP，檔名為 `<tool-id>-X.Y.Z.zip`，大小上限 100 MB。解壓後根目錄直接包含 `tool.json` 和 Web／CLI 入口及其執行所需檔案。GitHub 自動產生的 Source code ZIP 有外層資料夾，請另外上傳符合此格式的套件。
3. 把同版號的 `<tool-id>-X.Y.Z.update.json` 和 ZIP 一起上傳到同一個 Release 的 Assets。JSON 記錄版號、ZIP 檔名和最低相容 Hub 版本。更新器會用 GitHub 回傳的 SHA-256 和檔案大小驗證下載。

在 Toolbox 根目錄執行下列指令，會從各 repo 已提交的版本打包，並驗證 ZIP 可供更新器使用。輸出在 `dist/updates/`。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Pack-Updates.ps1 -PythonHome C:\Path\To\Python312 -Wheelhouse C:\Path\To\WindowsWheels
```

只打包單一工具時，加上 `-Package build-runner`。要從指定 tag 重建時，再加上 `-Ref v0.5.1`，版號請換成該工具已建立的 tag。工具套件預設支援 Hub 0.4.0 以上，需要更高版本時加上 `-MinHub X.Y.Z`。每個 ZIP 的收錄路徑列在 `Pack-Updates.ps1` 的 `$packages`。

`-PythonHome` 需要完整的 Windows CPython 3.11 以上（含 Tcl/Tk）。Build Runner、Code Flow、KVM Scope、HLK Viewer、Key Manager 和 Script Editor 的 ZIP 會附帶 Python。Key Manager 的 `-Wheelhouse` 需放入與該 Python 版本及架構相容的 `.whl`，包含 `pyproject.toml` 宣告的依賴與間接依賴。打包從本機 Wheelhouse 安裝，執行端不用裝 Python 或執行 pip。只打包 Hub、Agents Cfg Manager 或 Git Ref Manager 時，不必提供這兩個參數。

`-WorkingTree` 可從目前工作目錄製作本機試用包。公開發版請使用已提交的版本，並以各 repo 的新版 tag 分開打包。

可攜更新從完整版取出的共用 Python 放在 `updates\shared-python\`，工具用相對路徑找它。這裡有相容的 Python 時，Hub 可選擇輕量版。沿用 LocalAppData 更新的安裝仍可使用原本的共用 Python。Key Manager 的輕量 ZIP 包含自己的 Python 相依套件，並記錄所需的 Python 版本和平台。

「管理工具」可以解除安裝 Hub 下載的工具，保留其資料及共用 Python。官方工具的「清除資料」會在確認視窗列出目前使用的預設資料目錄。請先關閉工具的所有視窗。設定頁的「重設 Hub 設定」會清除外觀、指定的 Python 路徑、匯入清單、連結與顯示偏好。

Python 工具預設會另外產生 `<tool-id>-X.Y.Z-lite.zip`，可與內附 Python 的 ZIP 和更新 JSON 一起發布。Hub 0.4.3 會檢查本機 Python 3.11 以上和工具所需的套件，相容時使用輕量版，否則選擇完整版。Key Manager 也會檢查 pywebview、bcrypt 和 cryptography。確認視窗會顯示選中的套件及大小。

若目前只能發布輕量版，可對單一 Python 工具使用 `-LiteOnly` 和獨立的輸出資料夾，再上傳輕量 ZIP 和對應 JSON。這類 Release 需要 Hub 0.4.3 以上及已符合需求的本機 Python。獨立工具的自動更新仍下載完整版。

支援 JSON 的更新器會優先使用它，並繼續接受只有 `min-hub=X.Y.Z` Label 的舊更新。每個工具第一次發布含新版更新器的套件時，可同時保留這個 Label，讓已安裝的舊更新器也能看到該次更新。

### Hub 本身的更新

開啟 Hub 的「設定」頁會檢查 Toolbox 的公開 Releases。確認更新後，新 Hub 通過啟動檢查才會關閉舊 Hub 和它啟動的工具，瀏覽器會切到新版。原本的 `Open-Web.bat` 與 `Run-Hub.bat` 會載入已啟用的 Hub 版本。

在 Dev-Toolbox 的正式 Release 上傳 `dev-toolbox-X.Y.Z.zip` 和 `dev-toolbox-X.Y.Z.update.json`。套件根目錄包含同版號的 `tool.json`、`hub/` 和 `ui-kit/`。Hub 的 JSON 只需記錄版號和 ZIP 檔名。新版 Hub 會沿用原安裝目錄的工具及各自已下載的版本。

### 工具獨立啟動時更新

官方工具的獨立 Web 介面會在開啟時自動檢查，有新版才顯示下載圖示。HLK Viewer 和 Key Manager 的 Windows 桌面視窗也會自動檢查。確認安裝後，關閉工具，再用原本的啟動檔開啟新版。工具在 Toolbox 的 `tools/` 內時，獨立啟動與 Hub 共用已安裝的版本。

發布前從 Toolbox 執行 `powershell -NoProfile -ExecutionPolicy Bypass -File ui-kit\Sync-UiKit.ps1 -StandaloneOnly`。工具 ZIP 要包含同步後的更新程式、介面檔案和啟動檔，並與上方的 JSON 一起上傳。
