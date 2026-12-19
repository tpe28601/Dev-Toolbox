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

頁首的下拉選單是「設定檔」，旁邊的 ⋯ 選單可以另存、覆寫、改名和刪除。改了條件但還沒存時，名稱旁會顯示「未儲存的變更」。

| 分頁 | 內容 |
| --- | --- |
| 打包 | 來源資料夾、工作範圍、輸出位置和檔名樣式 |
| 還原 | 選 ZIP，選還原到原本位置或其他資料夾 |
| 部署複製 | 不經過 ZIP，用打包頁的範圍直接複製到另一個資料夾 |
| 紀錄 | 最近 100 筆工作，按日期分組，可以複製命令列指令或再做一次 |

三個動作頁都會自動預覽：填好或改了條件，下方就會顯示檔案數、大小、找不到和已排除的數量，不用另外按預覽。執行按鈕在底部固定列。

## 常用操作

### 打包

1. 填「來源資料夾」，或在「工作範圍」切換「專案／全域／專案＋全域」載入內建範圍。
2. 每一列是一個項目：用開關決定要不要收，點「＋排除」加排除樣式。項目是相對來源資料夾的檔案或資料夾，可以用 `*` 和 `?`，不能用 `..` 或絕對路徑。
3. 確認輸出資料夾和檔名樣式，看一下預覽的數字。
4. 按「執行打包」。同名 ZIP 已存在時會先問要不要覆蓋。

### 還原

1. 到「還原」把 ZIP 拖進來，或按一下選檔，也可以從「最近打包」直接挑。
2. 選「原本位置」或「其他資料夾」。原本位置在這台電腦上不存在時只能選其他資料夾。
3. 確認預覽的新增和覆蓋檔案，按「執行還原」。

<Shot file="cfg-manager/restore-1.png" alt="還原：選壓縮包與還原目標" />

### 部署到另一個專案

到「部署複製」填目標資料夾，確認預覽後按「執行複製」。來源預設跟打包頁相同，範圍也用打包頁的設定，要改範圍按「改範圍」回打包頁。

<Shot file="cfg-manager/deploy-1.png" alt="部署複製：來源與目標" />

### 重複使用同一組條件

按「存成設定檔…」把目前條件存起來，之後從頁首的下拉選單切換。設定檔會記住來源、範圍、輸出位置、檔名樣式和部署複製的目標。上次的條件也會自動記在 `_last.json`，重開網頁會接著用。

### 看紀錄、再做一次

「紀錄」頁可以依結果篩選。部分失敗或失敗的工作會列出失敗的檔案。每筆紀錄可以：

- **用同樣條件再做一次**：帶回當時的條件並切到對應分頁，確認預覽後再執行。
- **複製指令**：用設定檔執行時是 `-Profile` 指令；範圍單純時是 `-Item` 指令。範圍有排除樣式或全域項目時，會提示先存成設定檔。
- **複製路徑**：ZIP 或目標資料夾的位置。

<Shot file="cfg-manager/log-1.png" alt="紀錄：按日期分組的工作紀錄" />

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
- 覆蓋前會把舊檔複製到目標底下的 `_backup\<動作>-<時間>\`，關掉「覆蓋前先備份」就不備份。
- 來源和目標互相包含時直接拒絕。
- 不是本工具建立的 ZIP 拒絕解壓，ZIP 裡含 `..` 的路徑一律跳過。
- 項目路徑不能用 `..` 或絕對路徑跳出來源資料夾。
- 寫入時先寫到暫存檔再替換，寫入失敗時原檔不會不見。
- 預覽（命令列的 `-DryRun`）不會建立任何資料夾。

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
# 打包。-DryRun 只預覽；同名 ZIP 已存在時會先問，加 -Yes 直接覆蓋
.\Agents-Cfg-Manager.ps1 -Mode pack -SourceRoot C:\src\sample -OutZip C:\out\cfg.zip [-IncludeAuth] [-DryRun] -Yes

# 也可以只給輸出資料夾和檔名樣式
.\Agents-Cfg-Manager.ps1 -Mode pack -SourceRoot C:\src\sample -ZipDir C:\out -NamePattern 'cfg_<label>.zip' -Yes

# 查看 ZIP 內容
.\Agents-Cfg-Manager.ps1 -Mode list -Zip C:\out\cfg.zip

# 還原，覆蓋前自動備份
.\Agents-Cfg-Manager.ps1 -Mode unpack -Zip C:\out\cfg.zip -TargetRoot C:\src\sample_2 [-NoBackup] [-DryRun] -Yes

# 部署複製
.\Agents-Cfg-Manager.ps1 -Mode copy -SourceRoot C:\src\sample -TargetRoot C:\src\sample_2 [-Item AGENTS.md,.opencode] [-DryRun] -Yes
```

成功時 exit code 是 0；失敗或有任何檔案失敗時是 1。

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
| 預覽清單是空的 | 確認來源資料夾，以及項目的開關有打開 |
| 項目顯示「路徑不合法」 | 項目要寫相對來源資料夾的路徑，不能有 `..` 或磁碟代號 |
| 紀錄顯示「部分失敗」 | 展開那筆紀錄看失敗的檔案，常見原因是檔案被其他程式鎖住 |
| ZIP 被拒絕解壓 | 它沒有 `manifest.json`，請用本工具重新打包 |
| 覆蓋錯檔案 | 從目標底下的 `_backup\` 找回 |
| 來源或目標被拒絕 | 兩個資料夾不能互相包含 |
| 網頁停不掉 | 在啟動視窗按 `Ctrl+C` |

## 版本紀錄

見 [CHANGELOG](https://github.com/tpe28601/cfg-manager/blob/main/CHANGELOG.md)。
