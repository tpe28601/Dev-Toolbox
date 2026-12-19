# Agents Cfg Manager

打包、還原和部署 AI agent 的設定檔，例如 `opencode.json`、`AGENTS.md`、`Ai-Data\` 和 `.opencode\`（skills、agents、commands）。

<Shot file="cfg-manager/pack-1.png" alt="Agents Cfg Manager 的打包頁" />

## 做什麼

| 功能 | 說明 |
| --- | --- |
| 打包 | 把選定的設定檔壓成一個 ZIP，附清單 `manifest.json` |
| 解壓還原 | 從 ZIP 還原到原位置或另一個專案 |
| 部署複製 | 不經過 ZIP，直接把設定複製到另一個資料夾 |
| 設定檔 | 把來源、項目和輸出位置存成具名設定，網頁和 CLI 共用 |

所有動作都只新增或覆蓋，不會刪除目標的其他檔案。覆蓋前會備份舊檔。

## 安裝與啟動

- **透過 Hub**：在「管理工具」安裝，從側欄啟動。
- **單獨使用**：到 [Releases](https://github.com/tpe28601/cfg-manager/releases/latest) 下載 ZIP，解壓後執行：

| 啟動檔 | 用途 |
| --- | --- |
| `Run-Agents-Cfg-Manager-Web.bat` | 開啟網頁，預設 `http://127.0.0.1:8712`，按 `Ctrl+C` 停止 |
| `Run-Agents-Cfg-Manager.bat` | 開啟命令列選單 |

只需要 Windows 內建的 PowerShell 5.1，7.x 也可以。

## 畫面導覽

| 分頁 | 內容 |
| --- | --- |
| 打包 | 來源根目錄、工作範圍、輸出位置 |
| 解壓還原 | 選 ZIP，選還原到哪裡 |
| 部署複製 | 來源和目標資料夾 |
| 設定檔 | 已儲存的設定 |
| 歷史 | 最近 100 筆工作，可以複製對應的 CLI 指令 |

## 常用操作

### 打包

1. 填「來源根目錄」，或按「載入內建範圍…」選專案、全域或全部。
2. 在「工作範圍」勾選項目。每個項目是相對來源根目錄的檔案或資料夾，可以用 `*` 和 `?`，也可以加排除樣式。
3. 按「預覽（Dry-Run）」確認清單。
4. 選輸出資料夾，按「執行打包」。

### 還原

1. 到「解壓還原」選 ZIP，按「載入資訊」。
2. 選「還原到壓縮包原本位置」或「自訂目標」。
3. 按「預覽（Dry-Run）」，確認新增和覆蓋的檔案後按「執行解壓」。

<Shot file="cfg-manager/restore-1.png" alt="解壓還原：選壓縮包與還原目標" />

### 部署到另一個專案

到「部署複製」填來源和目標，預覽後執行。它使用「打包」頁目前的工作範圍。

<Shot file="cfg-manager/deploy-1.png" alt="部署複製：來源與目標" />

### 重複使用同一組條件

在「打包」頁按「儲存目前條件為設定檔…」，之後從「設定檔」載入。上次的條件也會自動記在 `_last.json`。

## 設定說明

### 內建範圍

| 範圍 | 內容 |
| --- | --- |
| 專案 | `opencode.json`、`opencode.jsonc`、`AGENTS.md`、`Ai-Data\`、`.opencode\` |
| 全域 | `~\.config\opencode`，預設停用，可以自行啟用 |
| 全部 | 專案加全域 |

`Ai-Data` 可能很大。只想包一部分時，改用自訂項目，例如 `Ai-Data\kb\*`，或加排除樣式。

### 安全規則

- `node_modules` 和 `opencode.db*` 一律排除。
- `auth.json`（`~\.local\share\opencode\`）預設不收，要明確勾選。收錄時放在 ZIP 的 `.share\`。這種 ZIP 含有登入資訊，不要分享。
- 覆蓋前的舊檔搬到目標旁的 `_backup\<動作>-<時間>\`，勾選「不備份直接覆蓋」可以關掉。
- 來源和目標互相包含時直接拒絕。
- 不是本工具建立的 ZIP 拒絕解壓，ZIP 裡含 `..` 的路徑一律跳過。

### 資料存放位置

`%LOCALAPPDATA%\DevToolbox\agents-cfg-manager\`：

| 內容 | 位置 |
| --- | --- |
| 設定檔 | `profiles\<名稱>.json` |
| 上次條件 | `profiles\_last.json` |
| 工作歷史 | `job-history.jsonl` |
| 預設輸出 | `packs\` |

## CLI

```powershell
# 打包。-DryRun 只預覽
.\Agents-Cfg-Manager.ps1 -Mode pack -SourceRoot C:\src\sample -OutZip C:\out\cfg.zip [-IncludeAuth] [-DryRun] -Yes

# 查看 ZIP 內容
.\Agents-Cfg-Manager.ps1 -Mode list -Zip C:\out\cfg.zip

# 還原，覆蓋前自動備份
.\Agents-Cfg-Manager.ps1 -Mode unpack -Zip C:\out\cfg.zip -TargetRoot C:\src\sample_2 [-NoBackup] [-DryRun] -Yes

# 部署複製
.\Agents-Cfg-Manager.ps1 -Mode copy -SourceRoot C:\src\sample -TargetRoot C:\src\sample_2 [-Item AGENTS.md,.opencode] [-DryRun] -Yes
```

成功時 exit code 是 0，失敗是 1。

設定檔的指令：

```powershell
# 建立：只包特定項目
.\Agents-Cfg-Manager.ps1 -Mode profile -Action save -Name PlatformA標準包 -SourceRoot C:\src\sample -Item AGENTS.md,opencode.json,'.opencode\skills'

# 用設定檔打包
.\Agents-Cfg-Manager.ps1 -Mode pack -Profile PlatformA標準包 -Yes

# 管理
.\Agents-Cfg-Manager.ps1 -Mode profile -Action list
.\Agents-Cfg-Manager.ps1 -Mode profile -Action show   -Name PlatformA標準包
.\Agents-Cfg-Manager.ps1 -Mode profile -Action delete -Name PlatformA標準包
```

## 疑難排解

| 狀況 | 處理 |
| --- | --- |
| 預覽清單是空的 | 確認來源根目錄，以及項目有勾選「用」 |
| ZIP 被拒絕解壓 | 它沒有 `manifest.json`，請用本工具重新打包 |
| 覆蓋錯檔案 | 從目標旁的 `_backup\` 找回 |
| 來源或目標被拒絕 | 兩個資料夾不能互相包含 |
| 網頁停不掉 | 在啟動視窗按 `Ctrl+C` |

## 版本紀錄

見 [CHANGELOG](https://github.com/tpe28601/cfg-manager/blob/main/CHANGELOG.md)。
