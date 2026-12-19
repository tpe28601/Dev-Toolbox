# Build Runner

在 Windows 本機執行建置流程，管理多個專案資料夾、參數、排程、產出物和建置紀錄。網頁、CLI 和 MCP 共用同一份資料和佇列。

<Shot file="build-runner/overview-1.png" alt="Build Runner 總覽" />

## 做什麼

- 把建置步驟存成 Recipe，選資料夾就能開始建置。
- 同時管理多個 Workspace。同一個資料夾的工作會排隊，依序執行。
- 即時看 log，自動找出第一個真正的錯誤。
- 建置成功後依規則收集、改名或壓縮產出物。
- 每日或每週定時建置。
- 讓 AI 透過 MCP 啟動建置和讀 log。

## 安裝與啟動

- **透過 Hub**：在「管理工具」安裝，從側欄啟動。
- **單獨使用**：到 [Releases](https://github.com/tpe28601/build-runner/releases/latest) 下載 ZIP，解壓後執行 `Run-Web.bat`。完整版自帶 Python；輕量版使用電腦上的 Python。從原始碼執行需要 Python 3.10 以上。

網頁預設是 `http://127.0.0.1:8740`。Git 狀態、worktree 和切換分支功能需要 Git for Windows。

## 畫面導覽

| 分頁 | 內容 |
| --- | --- |
| 總覽 | 執行中和排隊中的工作、今天的結果、同時執行上限 |
| Build | 選資料夾和 Recipe，調整這一次的參數，開始建置 |
| 紀錄 | 所有 Job、即時 log、AI 分析和歷史管理 |
| Workspace | 登錄專案資料夾，查看 Git 狀態 |
| 流程 | Recipe、參數表與 preset、產出物、排程 |
| 設定 | 切換分支、歷史保留、通知、互動提示和 AI 分析 |

## 常用操作

### 第一次建置

1. 到「Workspace」新增專案資料夾。Git repo 也可以按「列出 worktree」，把多個 worktree 一起匯入。

   <Shot file="build-runner/first-1.png" alt="Workspace：登錄專案資料夾" />

2. 到「流程 › Recipe」選一個內建範例，按「複製為新 Recipe」，改成自己的指令和工作子資料夾。

   <Shot file="build-runner/first-2.png" alt="流程 › Recipe：編輯步驟" />

3. 到「Build」依序選資料夾、選 Recipe，底部會即時顯示實際要跑的指令。確認後按「開始 Build」。

   <Shot file="build-runner/first-3.png" alt="Build：選資料夾、選 Recipe、確認指令" />

4. 到「紀錄」看即時輸出。

   <Shot file="build-runner/first-4.png" alt="紀錄：Job 清單與即時 log" />

沒有現成專案時，可以用一個批次檔練習。把下面內容存成空資料夾裡的 `hello.bat`，新增一個 Recipe，步驟的工作子資料夾填 `.`，參數陣列填 `["hello.bat"]`：

```bat
@echo off
>hello.txt echo Hello Toolbox
if errorlevel 1 exit /b 1
type hello.txt
```

### 只調整這一次

在 Build 頁的「這次的調整」可以按 × 拿掉參數、加參數，或關掉產出物，不會改到 Recipe。想留下來時按「存回 Recipe」或「另存成新 Recipe」。

### 看 log

- 搜尋文字，或用「上一筆」「下一筆」在 error、fail、warning 之間跳。
- 建置停在「按任意鍵」這類提示時，按「按 Enter 繼續」。
- 執行中可以停止或重新建置。重新建置會從第一步開始，原本的紀錄會保留。

腳本結束代碼是 0 但 log 裡有編譯、連結或打包錯誤時，Job 仍會標成失敗，並寫出是第幾行。這時不會複製產出物。

### 指定 branch 或 commit

這項預設關閉，到「設定 › 執行與 Build」打開。打開後 Build 頁會多一區：

- 填 branch、遠端 branch 或 commit SHA，建置前會先切過去並更新 Submodule。留空就建置目前的內容。
- 按「選擇 Branch／Commit…」可以勾選多個目標，排成佇列依序建置。
- 資料夾有未提交的變更時，切換會失敗。

::: warning 強制切樹
勾選「強制切樹」會丟棄未提交的追蹤檔案變更；選遠端分支時，也會把同名的本機分支重置到遠端的位置。未追蹤的檔案會保留。勾選前會先確認。
:::

### 使用參數表

1. 到「流程 › 參數表與 preset」匯入 Markdown、CSV、XLSX 或 JSON。CSV 和 XLSX 的第一列要有 `flag`（或「參數」）欄。
2. 在 Recipe 選這份參數表。
3. 在 Build 頁搜尋並加入參數，或套用 preset。

不能同時使用的參數寫在「互斥規則」，每行一組。同時選到時會提示。

### 收集產出物

1. 到「流程 › 產出物」新建規則組，設定要收哪些檔案、排除項、改名範本、目的地和是否壓成 ZIP。
2. 選 Workspace 按「預覽產出物」，確認清單。
3. 在 Recipe 的「成功後套用產出物規則」選這組規則，之後建置成功就會自動整理。

<Shot file="build-runner/artifacts-1.png" alt="流程 › 產出物：規則與可用變數" />

同名檔案會自動加序號，不會覆蓋。可用的變數列在畫面上。「資料來源」選 Repo 根時，路徑從 Git 工作樹的最上層算起。

### 定時建置

到「流程 › 排程」新增每日或每週排程。它使用 Windows 工作排程和本機時間，Build Runner 和 Hub 都關閉時也會執行。

### 路徑太長

建置工具受路徑長度限制時，到 Workspace 的「建置短路徑」按「使用建議路徑」。建置時會經由一個較短的連結（junction）進入同一個專案，原本的檔案不會搬動。留空即停用。

## 設定說明

### 設定包

設定包（`.brpack.json`）把 Recipe、參數表、preset 和產出物規則打包成一個檔案，方便和團隊共用或換電腦。它不含 Workspace 路徑。

- **匯出**：在「流程」按「匯出設定包」，勾選內容後下載。內容含絕對路徑或你的使用者名稱時會提醒。
- **匯入**：按「匯入設定包」選檔。名稱重複的項目逐一選「覆蓋」「改名」或「略過」，確認後才寫入。被覆蓋的原檔會備份到 `backups\pack-import-<時間>\`。

改名的參數表或產出物規則，包內引用它的 Recipe 會一起改用新名稱。引用的項目不在包裡也不在本機時會提示。範例見 [sample.brpack.json](https://github.com/tpe28601/build-runner/blob/main/examples/sample.brpack.json)。

### AI 分析

預設關閉，到「設定 › AI 分析設定」啟用。啟用後可以在紀錄頁複製提示詞，或把 log 送到 OpenCode 或自訂端點。OpenCode 的執行檔請填 `.exe` 的絕對路徑。

::: warning
送到自訂端點時，log 內容會離開這台電腦。先確認端點是你信任的。
:::

### 資料存放位置

`%LOCALAPPDATA%\DevToolbox\build-runner\`。可以用環境變數 `DEVTOOLBOX_DATA` 或 `--data-dir` 換位置。

資料格式和完整行為見 [SPEC.md](https://github.com/tpe28601/build-runner/blob/main/docs/SPEC.md)。

## CLI

```powershell
.\Run-CLI.bat workspace-add --name PlatformA --path 'C:\src\sample'
.\Run-CLI.bat workspaces --json
.\Run-CLI.bat run --workspace PlatformA --recipe 'Clean + Build' --dry-run
.\Run-CLI.bat run --workspace PlatformA --recipe 'Clean + Build' --wait
.\Run-CLI.bat import-params .\examples\paramset-sample.json --name sample
.\Run-CLI.bat history --export csv --out .\build-history.csv
```

| 指令 | 作用 |
| --- | --- |
| `workspaces`、`workspace-add`、`worktrees` | 列出、新增 Workspace，列出 worktree |
| `run` | 建立 Job。`--dry-run` 只顯示指令，`--wait` 等建置完成 |
| `jobs`、`status`、`stop` | 列出、查詢、停止 Job |
| `triage` | 分析一個 Job 或 log 檔 |
| `history` | 列出或匯出歷史 |
| `import-params` | 匯入參數表 |
| `export-pack`、`import-pack` | 匯出、匯入設定包 |
| `concurrency` | 查看或修改同時執行上限 |

加上 `--json` 會輸出 JSON。完整參數用 `Run-CLI.bat <指令> --help` 查看。

設定包的指令：

```powershell
.\Run-CLI.bat export-pack --out .\team.brpack.json --all
.\Run-CLI.bat export-pack --out .\platforma.brpack.json --recipe 'PlatformA Release' --paramset PlatformA
.\Run-CLI.bat import-pack .\examples\sample.brpack.json --dry-run
.\Run-CLI.bat import-pack .\team.brpack.json --on-conflict rename
```

`export-pack` 可以重複指定 `--recipe`、`--paramset`、`--preset 參數表/preset` 和 `--artifact-rule`。只指定參數表時會一併帶上它的 preset。`import-pack` 遇到重複的名稱時，要用 `--on-conflict overwrite|rename|skip` 指定處理方式，否則不會寫入（exit code 4）。

## MCP

把下面設定合併到 `opencode.json`，路徑換成實際的絕對路徑：

```json
{
  "mcp": {
    "build-runner": {
      "type": "local",
      "command": ["python", "C:/tools/Dev-Toolbox/tools/Build-Runner/mcp_server.py"],
      "enabled": true
    }
  }
}
```

AI 可以列出 Workspace、Recipe、參數和歷史，啟動或停止 Job，以及搜尋、讀取和判讀 log。建置只能使用既有的 Recipe 和參數表，一次最多讀 400 行 log。

## 疑難排解

| 狀況 | 處理 |
| --- | --- |
| 網頁打不開 | 看啟動視窗的 `READY` 那一行，預設 port 可能被占用 |
| CLI 或 MCP 看不到 Workspace | 確認它們和網頁使用同一個資料夾（`--data-dir`） |
| Job 一直在排隊 | 同一個資料夾有另一個 Job 在跑，或已達同時執行上限 |
| 切換 branch 失敗 | 先提交或暫存資料夾裡的變更 |
| 結束代碼 0 卻顯示失敗 | log 裡有建置錯誤，看 Job 標示的那一行 |
| 產出物沒有複製 | 看規則的資料來源和排除項，並確認這次沒有關掉產出物 |

## 版本紀錄

見 [CHANGELOG](https://github.com/tpe28601/build-runner/blob/main/CHANGELOG.md)。
