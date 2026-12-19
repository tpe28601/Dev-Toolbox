# Key Manager

在 Windows 上管理 SSH 和 GPG 金鑰，並設定 Git 的作者和簽章。它呼叫 Git for Windows 內建的工具，自己不做加密運算，也不會顯示或匯出私鑰。

<Shot file="key-manager/overview-1.png" alt="Key Manager 總覽" />

## 做什麼

| 功能 | 說明 |
| --- | --- |
| SSH 金鑰 | 列出、建立（RSA 4096、ED25519）、複製或匯出公鑰、刪除 |
| SSH Agent | 查看狀態、加入或移除金鑰。只能停止由 Key Manager 啟動的 Agent |
| GPG 金鑰 | 列出、建立、複製或匯出 ASCII Armor 公鑰、刪除 |
| Git 設定（全域） | 設定 commit 作者，以及 commit 和 tag 的自動簽章 |
| 資料夾設定 | 讓不同資料夾底下的 Repo 使用不同的作者和金鑰 |
| 備份與還原 | 備份 Repo 的 Git 設定，還原前可以預覽 |

列表的「使用位置」會顯示每把金鑰被全域設定、哪些資料夾設定或 `~/.ssh/config` 的 Host 使用，刪除前也會再列一次。

## 安裝與啟動

- **透過 Hub**：在「管理工具」安裝，從側欄啟動。
- **桌面版**：到 [Releases](https://github.com/tpe28601/key-manager/releases/latest) 下載 `KeyManager.exe`，直接執行。
- **從原始碼執行**：見[開發](#開發)。

| 需求 | 用途 |
| --- | --- |
| Windows 10 或 11 | 執行環境 |
| Git for Windows | 預期裝在 `C:\Program Files\Git` |
| Microsoft Edge WebView2 Runtime | 桌面版 |
| Python 3.11 以上 | 從原始碼執行 |

桌面版和網頁版的介面相同。網頁版不能使用「匯出存檔」這類原生視窗，會提示改用桌面版。

## 畫面導覽

| 頁面 | 內容 |
| --- | --- |
| 總覽 | SSH、GPG、Git 作者、簽章和資料夾設定的目前狀態 |
| SSH 金鑰 | 公鑰清單和「管理 Agent」 |
| GPG 金鑰 | 金鑰清單、指紋和到期日 |
| Git 設定（全域） | 作者資訊、commit 與 tag 簽章 |
| 資料夾設定 | 各資料夾的 Profile 和「檢查生效值」 |
| 備份與還原 | 建立備份、預覽和還原 |

## 常用操作

### 建立 SSH 金鑰

1. 到「SSH 金鑰」，按「建立 SSH 金鑰」。
2. 確認名稱和演算法，預設是 `id_rsa` 和 RSA 4096。
3. 依需要填 Email／Comment 和 Passphrase，按「建立」。
4. 複製公鑰，貼到 Git 服務的 SSH 設定頁。

<Shot file="key-manager/ssh-1.png" alt="SSH 金鑰清單" />

只分享 `.pub` 公鑰。

### 把 SSH 金鑰加進 Agent

在 SSH 金鑰列表按「加入 Agent」。Agent 還沒啟動時會自動啟動；有 Passphrase 的金鑰會跳出 Git for Windows 的 AskPass 視窗。下次開啟 Key Manager 時，仍在執行的 Agent 會自動接回。

### 建立 GPG 金鑰

1. 到「GPG 金鑰」，按「建立 GPG 金鑰」。
2. 填 Name 和 Email，選演算法和有效期限。
3. 在 GnuPG 跳出的 Pinentry 視窗設定 Passphrase。

<Shot file="key-manager/gpg-1.png" alt="GPG 金鑰頁" />

### 設定作者和簽章

1. 到「Git 設定（全域）」，填名稱和電子郵件，按「儲存作者資訊」。
2. 選 GPG 簽章金鑰。
3. 打開「啟用自動簽章（Commit 與 Tag）」，按「套用簽章設定」。兩項會一起開啟或關閉。

<Shot file="key-manager/git-1.png" alt="Git 設定（全域）：作者與簽章" />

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

1. 在「資料夾設定」按「新增設定」，填入名稱，再加入要套用的資料夾。
2. 指定 Commit 作者名稱、信箱和 GPG 簽章金鑰，並分別決定 Commit、Tag 是否自動簽章。使用 SSH 連線的 Git 遠端可指定 SSH 金鑰，或填入自訂的 `core.sshCommand`。
3. 選「沿用全域」的欄位會從這份 Profile 省略，Git 會依設定優先順序取值。儲存後按「檢查生效值」，選擇實際的 Repo 或 Repo 內的資料夾，查看每個值的來源檔案與層級。

Key Manager 將設定存入 Profile 檔，再透過全域 `.gitconfig` 的 `includeIf.gitdir/i:` 依 Repo 的 Git 目錄位置載入。主 Repo 的 Git 目錄也會影響 linked worktree 套用哪份設定，因此可用「檢查生效值」確認。若全域設定出現在 Profile 之後並蓋掉同名欄位，Profile 卡片會提供「修正順序」。

手動建立的 `includeIf` 也會列為外部設定檔，可在介面中編輯。刪除這類 Profile 時會解除資料夾關聯，外部設定檔會保留。

<Shot file="key-manager/profiles-1.png" alt="資料夾設定（Profiles）" />

### 備份與還原

- **所在的單一 Repo**可選 Repo 根目錄或 Repo 內的資料夾。**掃描底下的多個 Repo**可選上層資料夾，備份所選位置本身的 Repo 及掃描找到的最多 50 個子 Repo。
- 手動備份的內容是 Repo 的本機 Git 設定檔，通常是 `.git/config`。linked worktree 使用共用的 Repo 設定檔。
- 清單也會顯示資料夾設定操作留下的全域 `.gitconfig` 和 Profile 備份。每個設定檔保留最近 20 份。
- 選擇一份備份即可預覽內容及目標檔案。按「還原所選備份」後會再次顯示目標，確認後才會還原。若目標檔案已存在，會先備份目前版本。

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

Key Manager 主要呼叫這些固定路徑的執行檔：

```text
C:\Program Files\Git\cmd\git.exe
C:\Program Files\Git\bin\bash.exe
C:\Program Files\Git\usr\bin\gpg.exe
C:\Program Files\Git\usr\bin\ssh.exe
C:\Program Files\Git\usr\bin\ssh-add.exe
C:\Program Files\Git\usr\bin\ssh-agent.exe
```

AskPass 常見位置：

```text
C:\Program Files\Git\mingw64\libexec\git-core\git-gui--askpass.exe
```

## CLI

Key Manager 沒有金鑰管理的子命令，命令列只用來啟動網頁版。這個模式不需要 pywebview：

```powershell
python web_server.py                # 預設 port 8730，被占用時往上找
python web_server.py --open-browser # 啟動後開瀏覽器
```

服務只綁定 `127.0.0.1`，按 `Ctrl+C` 停止。環境沒有 `cryptography` 套件時，會改用本機的 `ssh-keygen` 產生 SSH 金鑰。

## 疑難排解

| 狀況 | 處理 |
| --- | --- |
| 金鑰清單是空的 | 確認 Git for Windows 的安裝位置、使用者帳號，以及設定的 SSH 資料夾 |
| 簽章失敗 | 確認選的是有私鑰的 GPG 金鑰，並且 Pinentry 視窗沒有被擋在後面 |
| 生效的作者不是預期的 | 在「資料夾設定」按「檢查生效值」，看每個值來自哪個檔案。Repo 自己的設定優先 |
| Profile 被全域設定蓋掉 | 在 Profile 卡片按「修正順序」 |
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
