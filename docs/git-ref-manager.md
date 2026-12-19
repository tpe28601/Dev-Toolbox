# Git Ref Manager

同一個專案在電腦上有好幾份 clone 時，只要其中一份 fetch 過，就能離線同步到其他幾份，連同 Submodule 一起處理。也能建立 worktree。

<Shot file="git-ref-manager/sync-1.png" alt="Git Ref Manager 的本地同步頁" />

## 做什麼

| 功能 | 說明 |
| --- | --- |
| 本地同步 | 把 A 的 `origin/*` 離線同步到一個或多個 B，可以一併備份 A 的本地分支和處理 Submodule |
| Fetch | 讓一份或兩份 clone 各自連線 fetch origin |
| Worktree | 在新資料夾簽出新分支，建立前先檢查名稱、路徑和起點 |
| Auto 模式 | 不需要互動的同步，適合排程或腳本 |

安全原則：

- 只更新 Git ref 和必要的 commit 物件。不 push、不 reset、不 checkout、不刪除 B 多出來的 ref，也不改工作目錄。
- B 的 origin 和 A 不同時會先提醒，確認後才執行。Auto 模式遇到這種情況會直接中止。
- 唯一會寫入工作目錄的是「從 A 初始化」Submodule，而且要你主動按下。

## 安裝與啟動

- **透過 Hub**：在「管理工具」安裝，從側欄啟動。
- **單獨使用**：到 [Releases](https://github.com/tpe28601/git-ref-manager/releases/latest) 下載 ZIP，解壓後執行：

| 啟動檔 | 用途 |
| --- | --- |
| `Run-Git-Ref-Manager-Web.bat` | 開啟網頁（建議），預設 `http://127.0.0.1:8756` |
| `Run-Git-Ref-Manager.bat` | 開啟命令列選單 |

需要 [Git for Windows](https://git-scm.com/download/win)，以及 Windows PowerShell 5.1 或 PowerShell 7 以上。不需要系統管理員權限。

第一次使用，建議先拿一份壞了也沒關係的 clone 測試。

## 畫面導覽

| 分頁 | 內容 |
| --- | --- |
| 本地同步 | 來源 A、目的 B、要同步的項目和預覽結果 |
| Fetch | 對 Repo 執行 `git fetch origin` |
| Worktree | 建立新的工作資料夾 |
| 紀錄 | 最近 100 筆工作和 log |

頁首可以選設定檔，執行中會出現進度，點一下看 log。「?」是目前分頁的說明。

## 常用操作

### 本地同步

1. 填入來源 Repo A，再按「新增目的 Repo」加入一個或多個 B。填好會自動驗證：A 底下顯示分支、origin、Submodule 數量；每個 B 底下顯示狀態（✓ 可以同步、⚠ origin 和 A 不同、✗ 無法使用與原因）。
2. 在「同步什麼」打開要同步的項目：origin 分支、備份 A 的本地分支（命名空間可自訂，預設 `refs/sync/source-heads`；換命名空間後舊路徑的備份不會再更新，要清理請自行 `git update-ref -d`）、Submodule 一起同步（按「選擇…」逐顆勾選）。
3. 「B 比較新或分岔時也以 A 為準」預設關閉：B 的分支比 A 新、或兩邊各自有 commit 時會略過並列出來。打開後一律改成 A 的位置。
4. 條件齊全就會自動預覽，改了任何條件會自動重算。預覽顯示新增、更新、略過、需要確認 4 個數字，每個目的 Repo 可以展開看每個 ref 的變動和略過原因。
5. 按底部「執行同步」，確認一次就開始。執行前會檢查 A、B 從預覽之後有沒有變動，有變就不套用並自動重新預覽。B 的 origin 和 A 不同時預設不執行，要一起做請打開「origin 不同也執行」。

**從 A 初始化 Submodule**：B 的某個 Submodule 還沒初始化、但 A 已經初始化時，Submodule 對話框裡會出現「從 A 初始化到 …」按鈕。它會用 A 的本機複製在 B 裡 clone 並 checkout 這個 Submodule，全程離線。完成後這個 Submodule 的 origin 維持原本的遠端，並帶入 A 的 origin 分支，之後同步會照常處理。

<Shot file="git-ref-manager/sync-2.png" alt="預覽結果：新增、更新、略過與需要確認" />

### Fetch origin

1. 到「Fetch」填 A，需要時再填 B。
2. 選擇是否加 `--prune`，以及是否一起 fetch 已初始化的 Submodule。
3. 按「開始 Fetch」並確認。

它會連線到遠端，但不會跳出帳號密碼視窗。需要登入時會直接失敗並寫在 log。A 和 B 屬於同一個 repository 時只 fetch 一次。

<Shot file="git-ref-manager/fetch-1.png" alt="Fetch：選 Repo 與選項" />

### 建立 Worktree

1. 到「Worktree」填來源 Repo、放在哪個資料夾底下，以及新分支名稱。
2. 需要時改資料夾名稱和起點。起點預設是 HEAD，可以填分支、tag 或 commit。
3. 右側的檢查全部通過後，按「建立 Worktree」。

<Shot file="git-ref-manager/worktree-1.png" alt="Worktree：邊填邊檢查" />

Submodule 不會自動初始化，需要時在新資料夾執行 `git submodule update --init`。移除請用 `git worktree remove`。

### 查看紀錄

到「紀錄」選一筆工作，可以搜尋 log、只顯示符合的行，或複製。自動預覽不會留下紀錄。

## 設定說明

### 設定檔

在頁首選設定檔，「⋯」選單可以另存、覆寫、改名和刪除。設定檔包含三個分頁的路徑、選項和 Submodule 勾選。任何變更也會記成「上次設定」，重新打開時自動還原。

### 資料存放位置

```text
%LOCALAPPDATA%\DevToolbox\git-ref-manager\
├─ profiles\        Web 版設定檔（<名稱>.json、_last.json）
└─ history.jsonl    工作歷史（最近 100 筆）
```

位置的優先順序：`-DataDir`，其次是 `%DEVTOOLBOX_DATA%\git-ref-manager`，最後才是上面的預設位置。

### 網頁伺服器參數

```powershell
.\Git-Ref-Manager-Web.ps1 [-Port 8756] [-OpenBrowser] [-DataDir <路徑>] [-ParentPid <pid>] [-HubOrigin <url>]
```

| 參數 | 說明 |
|---|---|
| `-Port` | 指定 port；有指定時只試這一個 |
| `-OpenBrowser` | 啟動後自動開瀏覽器 |
| `-DataDir` | 資料夾位置（見下方） |
| `-ParentPid` | 父行程（例如 Dev-Toolbox Hub）結束時，自動關閉 |
| `-HubOrigin` | Hub 的實際網址，允許它嵌入本頁 |

啟動成功時，stdout 第一行會印出 `READY http://127.0.0.1:<port>`。

## CLI

`Run-Git-Ref-Manager.bat` 的選單：

```text
[1] 本機 A → 多個目的 Repo 同步 Ref（可含遞迴 Submodule，離線）
[2] 兩份 Repo 各自 Fetch origin（可含遞迴 Submodule，需網路）
[3] 建立 Worktree（共用 origin/*）
[4] Auto：同步 origin/* ＋ 所有 Submodule（可多個目的，彙總預覽，一次確認）
```

### Auto 模式

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File Git-Ref-Manager.ps1 `
  -Src C:\src\sample -Dst C:\src\sample_2 -Auto -Yes

# 多個目的端（分號分隔，可與 -Dst 併用，會自動去重）
powershell -NoProfile -ExecutionPolicy Bypass -File Git-Ref-Manager.ps1 `
  -Src C:\src\sample -DstList "C:\src\sample_2;C:\src\sample_3" -Auto -Yes
```

| 參數 | 說明 |
|---|---|
| `-Src` | 來源 Repo A |
| `-Dst`／`-DstList` | 目的 Repo；`-DstList` 用分號分隔多個 |
| `-Auto -Yes` | 非互動執行（兩個一起用，而且一定要指定 `-Src` 和目的端） |
| `-BackupHeads` | 一併把 A 的本地 Branch 備份到 `refs/sync/source-heads/*` |
| `-Version`／`-Help` | 顯示版本／用法 |

**Exit code**

| 代碼 | 意義 |
|---|---|
| 0 | 全部成功 |
| 1 | 失敗 |
| 2 | 成功，但有略過的項目（D/F 衝突、跳過的 Submodule） |
| 3 | 參數不正確 |
| 5 | 環境不符（找不到 git） |

排程範例（每天 09:00）：

```bat
schtasks /Create /TN "SyncRepoRefs" /SC DAILY /ST 09:00 /F ^
  /TR "powershell -NoProfile -ExecutionPolicy Bypass -File C:\Tools\git-ref-manager\Git-Ref-Manager.ps1 -Src C:\src\sample -Dst C:\src\sample_2 -Auto -Yes"
```

## 已知限制

- **Submodule**：只處理兩邊都已初始化、而且路徑對得上的 Submodule。沒初始化、或兩邊 origin URL 不同的會跳過並回報。同步流程不會自動 clone 或切換版本。
- **D/F 衝突**：同一個名字在 A 是資料夾、在 B 是分支（例如 A 有 `feature/x`，B 有 `feature`）時，會略過那個 Ref 並回報。要解決，請手動刪掉目的端過時的追蹤 Ref。
- **只差大小寫的 Ref**（例如 `Alice` 和 `alice`）在 Windows 上沒辦法穩定比對，會一律略過並回報。這是固定的現象，不是操作失敗。
- `refs/remotes/origin/HEAD` 這類 symbolic ref 一律略過。

## 疑難排解

| 狀況 | 處理 |
|---|---|
| 瀏覽器連不上 | 確認啟動視窗還開著，並看視窗上印的實際 port |
| 啟動時顯示「存取被拒」 | port 可能被 Windows 保留，用 `netsh interface ipv4 show excludedportrange protocol=tcp` 查看；不指定 `-Port` 會自動改用別的 port |
| 介面更新後沒變 | 按 `Ctrl+F5` 強制重新整理 |
| git 指令失敗 | 錯誤訊息都會顯示在「紀錄」頁的 Log 裡 |

## 開發

```text
Git-Ref-Manager.ps1          CLI 選單與 Auto 模式
Git-Ref-Manager-Web.ps1      網頁伺服器（HttpListener）
GitRefCore.ps1               CLI 與網頁共用的核心
cli-kit.ps1                  CLI 樣式（Dev-Toolbox 同步的複本）
ui\                          網頁前端
tests\Core.Tests.ps1         Pester 測試
tool.json                    Dev-Toolbox 工具描述檔
```

## 版本紀錄

見 [CHANGELOG](https://github.com/tpe28601/git-ref-manager/blob/main/CHANGELOG.md)。
