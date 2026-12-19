# 資料位置

設定、紀錄和工具資料都放在使用者自己的資料夾，不放在程式資料夾，所以更新或重新解壓不會動到它們。

```text
%LOCALAPPDATA%\DevToolbox\
├─ dev-toolbox-hub\      Hub 的設定、匯入清單、連結和圖示
├─ kvm-scope\
├─ build-runner\
├─ code-flow\
├─ git-ref-manager\
├─ hlk-viewer\
├─ script-editor\
├─ key-manager\
└─ agents-cfg-manager\
```

在檔案總管的網址列貼上 `%LOCALAPPDATA%\DevToolbox` 就能開啟。每個工具裡有哪些檔案，見各工具文件的「設定說明」。

## 換位置

優先順序由高到低：

1. 啟動參數 `--data-dir <路徑>`（PowerShell 工具是 `-DataDir`）。
2. 環境變數 `DEVTOOLBOX_DATA`，工具會使用底下以自己 id 命名的資料夾。
3. 預設的 `%LOCALAPPDATA%\DevToolbox\<id>`。

KVM Scope 的環境變數不同，用的是 `BIOS_AUTOMATION_DATA`，值直接就是資料夾路徑。

網頁、CLI 和 MCP 要看到同一份資料時，三者必須用同一個位置。

## 程式資料夾裡的檔案

| 路徑 | 用途 |
| --- | --- |
| `updates\` | 已下載的 Hub 和工具版本 |
| `.dev-toolbox-id` | Hub 用它在同一個帳號找回原本的設定，請保留 |

## 清除資料

- 單一官方工具：「管理工具」裡的「清除資料」，確認視窗會列出要清除的資料夾。先關閉工具的所有視窗。
- Hub 設定：「設定 › 進階 › 重設 Hub 設定」。已安裝的工具和工具自己的資料會保留。
