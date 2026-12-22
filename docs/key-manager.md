# Key Manager

在 Windows 上管理 SSH 和 GPG 金鑰，並設定 Git 的作者和簽章。它呼叫 Git for Windows 內建的工具，自己不做加密運算，也不會顯示或匯出私鑰。

<Shot file="key-manager/overview-1.png" alt="Key Manager 總覽" />

## 做什麼

| 功能 | 說明 |
| --- | --- |
| SSH 金鑰 | 列出、建立（ED25519、RSA 4096）、複製或匯出公鑰、刪除（可還原） |
| SSH Agent | 查看狀態、加入或移除金鑰。只能停止由 Key Manager 啟動的 Agent |
| GPG 金鑰 | 列出、建立、複製或匯出 ASCII Armor 公鑰、刪除，標出快到期、已過期和已撤銷的金鑰 |
| Git 設定 | 全域的 commit 作者和自動簽章，以及讓不同資料夾底下的 Repo 使用不同作者和金鑰的資料夾設定 |
| 備份與還原 | 改設定前自動備份，也能手動備份 Repo 的 Git 設定；還原前可以預覽。刪除的 SSH 金鑰也在這裡還原 |

金鑰細節的「使用位置」會顯示它被全域設定、哪些資料夾設定或 `~/.ssh/config` 的 Host 使用，刪除前也會再列一次。

## 安裝與啟動

- **透過 Hub**：在「管理工具」安裝，從側欄啟動。
- **桌面版**：到 [Releases](https://github.com/tpe28601/key-manager/releases/latest) 下載 `KeyManager.exe`，直接執行。
- **從原始碼執行**：見[開發](#開發)。

| 需求 | 用途 |
| --- | --- |
| Windows 10 或 11 | 執行環境 |
| Git for Windows | 用來執行 git、gpg 和 ssh 工具。裝在其他位置也找得到，見[使用的外部程式](#使用的外部程式) |
| Microsoft Edge WebView2 Runtime | 桌面版 |
| Python 3.11 以上 | 從原始碼執行 |

桌面版和網頁版的介面相同。網頁版不能使用「匯出存檔」這類原生視窗，會提示改用桌面版。

## 畫面導覽

| 頁面 | 內容 |
| --- | --- |
| 總覽 | SSH、GPG、作者和簽章的狀態，「需要注意」清單（快到期的 GPG 金鑰、找不到的設定檔或資料夾等），以及實際使用的 Git、GPG 和設定檔位置 |
| SSH 金鑰 | 左邊是金鑰清單，右邊是選取金鑰的公鑰、指紋和使用位置；上方可切換 SSH 資料夾和管理 SSH Agent |
| GPG 金鑰 | 左邊是金鑰清單，右邊是指紋、到期日和使用位置 |
| Git 設定 | 上方是全域作者和簽章，下方是資料夾設定卡片和「檢查生效值」 |
| 備份與還原 | 依類型分組的備份清單，選一份就能預覽和還原 |

嵌在 Hub 裡時，分頁和重新整理按鈕照常顯示，服務狀態和深淺色由 Hub 處理。

## 常用操作

### 建立 SSH 金鑰

1. 到「SSH 金鑰」，按「建立 SSH 金鑰」。
2. 確認演算法和檔名。預設是 ED25519，檔名會自動帶 `id_ed25519`；已有同名檔案時會改帶 `id_ed25519_2` 這類不重複的名稱，自己輸入的檔名撞到也會提示。
3. 依需要填 Email／Comment 和 Passphrase，按「建立」。
4. 複製公鑰，貼到 Git 服務的 SSH 設定頁。

<Shot file="key-manager/ssh-1.png" alt="SSH 金鑰清單" />

只分享 `.pub` 公鑰。

刪除金鑰時，私鑰和 `.pub` 會移到 SSH 資料夾裡的 `.km-deleted\<時間>\`，可以在「備份與還原」的「已刪除」還原或永久刪除。

### 把 SSH 金鑰加進 Agent

在金鑰細節按「加入 Agent」；上方的「SSH Agent」按鈕可以查看 Agent 裡的金鑰、啟動或停止 Agent。Agent 還沒啟動時會自動啟動；有 Passphrase 的金鑰會跳出 Git for Windows 的 AskPass 視窗。下次開啟 Key Manager 時，仍在執行的 Agent 會自動接回。

### 建立 GPG 金鑰

1. 到「GPG 金鑰」，按「建立 GPG 金鑰」。
2. 填 Name 和 Email，選演算法和有效期限。
3. 在 GnuPG 跳出的 Pinentry 視窗設定 Passphrase。等待期間其他分頁照常可用，關掉對話框也會在背景繼續等。

<Shot file="key-manager/gpg-1.png" alt="GPG 金鑰頁" />

### 設定作者和簽章

1. 到「Git 設定」，在「全域作者」填名稱和 Email，按「儲存」。
2. 在「全域簽章」選簽章金鑰。已過期或已撤銷的金鑰不能選。
3. 打開「Commit 與 Tag 自動簽章」，按「套用」。兩項會一起開啟或關閉。

也可以在 GPG 金鑰細節按「設為全域簽章金鑰」。

<Shot file="key-manager/git-1.png" alt="Git 設定：全域作者、簽章與資料夾設定" />

套用後的全域設定大致如下：

```text
gpg.format=openpgp
gpg.program=C:\Program Files\Git\usr\bin\gpg.exe
user.signingkey=<完整 Fingerprint>
commit.gpgsign=true
tag.gpgSign=true
```

### 不同資料夾用不同設定

一份 Profile 可以套用到一或多個資料夾。以 `D:/Work/ClientA` 為例，將它加入公司用的 Profile 後，該資料夾及其子資料夾內的 Repo 就能共用公司的作者名稱、信箱和金鑰。

1. 在「Git 設定」下方按「新增資料夾設定」，填入名稱，再加入要套用的資料夾。
2. 每個欄位選「沿用全域」或「指定」：Commit 作者名稱、信箱、GPG 簽章金鑰、Commit 與 Tag 是否自動簽章，以及 SSH 連線用的金鑰。
3. 選「沿用全域」的欄位會從這份 Profile 省略，Git 會依設定優先順序取值。儲存後按「檢查生效值」，選擇實際的 Repo 或 Repo 內的資料夾，查看每個值的來源；來自資料夾設定的欄位會標出是哪一份。

Key Manager 將設定存入 Profile 檔，再透過全域 `.gitconfig` 的 `includeIf.gitdir/i:` 依 Repo 的 Git 目錄位置載入。主 Repo 的 Git 目錄也會影響 linked worktree 套用哪份設定，因此可用「檢查生效值」確認。若全域設定出現在 Profile 之後並蓋掉同名欄位，卡片會出現提醒和「修正順序」，卡片右上的「⋯」選單也有同樣的動作。

手動建立的 `includeIf` 也會列為外部設定檔，可在介面中編輯。刪除這類 Profile 時會解除資料夾關聯，外部設定檔會保留。

<Shot file="key-manager/check-1.png" alt="檢查生效值：每個欄位的實際值與來源" />

### 備份與還原

- 按「備份 Repo 設定…」，選 Repo 或上層資料夾。範圍選「這一個 Repo」時，可選 Repo 根目錄或 Repo 內的資料夾；選「底下所有 Repo」時，會備份所選位置本身的 Repo 及掃描找到的最多 50 個子 Repo。
- 手動備份的內容是 Repo 的本機 Git 設定檔，通常是 `.git/config`。linked worktree 使用共用的 Repo 設定檔。
- Key Manager 改全域 `.gitconfig` 或資料夾設定前會自動備份，一次操作只備份一次。每個設定檔保留最近 20 份，加上第一次修改前的原始檔（標「原始檔」，不會被刪掉）。
- 上方的分類可以只看全域 `.gitconfig`、資料夾設定、Repo 設定或已刪除的 SSH 金鑰。「開啟備份資料夾」會用檔案總管打開，網頁版也一樣。
- 選擇一份備份即可預覽內容及目標檔案。按「還原這份」後會再次顯示目標，確認後才會還原。若目標檔案已存在，會先備份目前版本。

<Shot file="key-manager/backups-1.png" alt="備份與還原：預覽全域 .gitconfig 備份" />

## 設定說明

### 安全設計

- UI **不提供** SSH / GPG Private Key 內容顯示，也不提供匯出。
- SSH Passphrase 不會被當成外部命令的參數傳遞。
- SSH Key 加入 Agent 時，Passphrase 由 Git for Windows AskPass 原生視窗處理。
- GPG Passphrase 全程交給 GnuPG / Pinentry，Key Manager 不讀取、不保存、不轉送。
- 所有 Windows 外部 subprocess 呼叫都以隱藏 Console 視窗執行。
- 本機保存的 SSH Agent 連線資訊只有 `SSH_AUTH_SOCK` / `SSH_AGENT_PID`，不含 Passphrase 或金鑰內容。

### 資料存放位置

- 網頁版：`%LOCALAPPDATA%\DevToolbox\key-manager\settings.json`。第一次啟動會從舊位置複製一份。
- 桌面版：`%LOCALAPPDATA%\KeyManager\`。

金鑰本身留在原本的 SSH 和 GnuPG 資料夾，不會搬動。

### 使用的外部程式

Key Manager 呼叫 Git for Windows 裡的這些程式（以預設安裝位置為例）：

```text
C:\Program Files\Git\cmd\git.exe
C:\Program Files\Git\bin\bash.exe
C:\Program Files\Git\usr\bin\gpg.exe
C:\Program Files\Git\usr\bin\ssh.exe
C:\Program Files\Git\usr\bin\ssh-add.exe
C:\Program Files\Git\usr\bin\ssh-agent.exe
C:\Program Files\Git\mingw64\libexec\git-core\git-gui--askpass.exe
```

Git for Windows 的位置依序這樣找：

1. 環境變數 `KM_GIT_ROOT` 指定的資料夾。
2. `Program Files` 底下的 `Git`。
3. PATH 上的 `git.exe` 所在的 Git 資料夾。
4. 使用者層級安裝的 `%LOCALAPPDATA%\Programs\Git`，以及 Scoop 的 `%USERPROFILE%\scoop\apps\git\current`。

實際用到的位置顯示在總覽的「環境」卡。都找不到時，錯誤訊息會列出找過的位置。

## CLI

Key Manager 沒有金鑰管理的子命令，命令列只用來啟動網頁版。這個模式不需要 pywebview：

```powershell
python web_server.py                # 預設 port 8730，被占用時往上找
python web_server.py --open-browser # 啟動後開瀏覽器
```

服務只綁定 `127.0.0.1`，按 `Ctrl+C` 停止。環境沒有 `cryptography` 套件時，會改用本機的 `ssh-keygen` 產生 SSH 金鑰。這時要建立有密碼的金鑰，需要安裝 Git for Windows；沒有安裝會顯示錯誤，不會建立金鑰。

## 疑難排解

| 狀況 | 處理 |
| --- | --- |
| 金鑰清單是空的 | 看總覽「環境」卡的 Git 和 SSH 資料夾是否正確；Git 裝在特殊位置時可用 `KM_GIT_ROOT` 指定 |
| 簽章失敗 | 確認選的是有私鑰的 GPG 金鑰，並且 Pinentry 視窗沒有被擋在後面 |
| 生效的作者不是預期的 | 在「Git 設定」按「檢查生效值」，看每個值來自哪個檔案。Repo 自己的設定優先 |
| Profile 被全域設定蓋掉 | 在資料夾設定卡片按「修正順序」 |
| 刪錯 SSH 金鑰 | 到「備份與還原」的「已刪除」按「還原到 SSH 資料夾」 |
| 無法停止 Agent | 它不是由 Key Manager 啟動的，請回到原本的程式關閉 |
| EXE 被 Defender 攔下 | 見下方說明 |

### Defender 誤判

Key Manager 使用 PyInstaller **單一 EXE** 封裝。未簽章、低下載量或由打包器產生的 Windows 應用程式，有機會被 Microsoft Defender 的機器學習或啟發式偵測誤判；停用 UPX 是為了減少額外的壓縮特徵，但不保證完全避免誤判。

若自行建置的 EXE 被偵測為 `Trojan:Win32/Wacatac.C!ml`：

1. 不要直接關閉 Defender 或替整個下載資料夾加入排除。
2. 確認原始碼與建置環境可信，並核對 SHA-256。
3. 將檔案提交 Microsoft Security Intelligence 進行誤判分析。
4. 對外正式發布時建議使用 Authenticode Code Signing 憑證簽署 EXE。

## 開發

從原始碼執行桌面版：

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -e .
key-manager
```

### 建置 EXE

在專案根目錄執行：

```text
build_windows_exe.bat
```

正式建置採用 **PyInstaller 單一 EXE**，並停用 UPX。完成後會輸出：

```text
dist\KeyManager.exe
dist\KeyManager.exe.sha256
```

SHA-256 檔可用來核對發布後的檔案完整性。

### 專案結構

```text
key-manager/
├── assets/
│   └── key_manager.ico
├── src/key_manager/
│   ├── git/              # Git for Windows 與 Git 全域設定
│   ├── gpg/              # GPG 掃描、建立、刪除、匯出與 Git Bash runtime
│   ├── ssh/              # SSH Key 與 SSH Agent
│   ├── web/              # pywebview bridge 與 Web UI
│   ├── command.py        # 安全的外部命令 runner
│   ├── metadata.py       # 應用程式版本與產品資訊
│   └── settings.py       # 本機設定
├── tests/                # pytest 測試
├── build_windows_exe.bat
├── run_windows.bat
├── key_manager.spec
├── pyproject.toml
├── version_info.txt
└── README.md
```

## 版本紀錄

見 [CHANGELOG](https://github.com/tpe28601/key-manager/blob/main/CHANGELOG.md)。第三方套件授權見 [THIRD_PARTY_NOTICES.md](https://github.com/tpe28601/key-manager/blob/main/THIRD_PARTY_NOTICES.md)。
