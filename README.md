# Dev-Toolbox

把 Windows 開發工具整合成一個本機入口，同時保留每個工具單獨使用的能力。

[文件](https://tpe28601.github.io/Dev-Toolbox/) · [下載最新版](https://github.com/tpe28601/Dev-Toolbox/releases/latest) · [CHANGELOG](CHANGELOG.md)

![Dev-Toolbox 主畫面](https://tpe28601.github.io/Dev-Toolbox/shots/hub/overview-1.png)

## 功能

| 工具 | 用途 | 文件 |
| --- | --- | --- |
| [KVM Scope](https://github.com/tpe28601/kvm-scope) | 看與操作實體 SUT（受測機）、收 UART log，也可以交給 AI 操作 | [文件](https://tpe28601.github.io/Dev-Toolbox/kvm-scope/) |
| [Build Runner](https://github.com/tpe28601/build-runner) | 本機建置流程、log、產出物與排程 | [文件](https://tpe28601.github.io/Dev-Toolbox/build-runner) |
| [Code Flow](https://github.com/tpe28601/code-flow) | BIOS 開機流程圖、函式關係與開機 log 對照 | [文件](https://tpe28601.github.io/Dev-Toolbox/code-flow) |
| [Git Ref Manager](https://github.com/tpe28601/git-ref-manager) | 在多份 clone 之間離線同步 Git ref，建立 worktree | [文件](https://tpe28601.github.io/Dev-Toolbox/git-ref-manager) |
| [HLK Viewer](https://github.com/tpe28601/hlk-viewer) | Windows HLK 測試結果檢視與報表匯出 | [文件](https://tpe28601.github.io/Dev-Toolbox/hlk-viewer) |
| [Script Editor](https://github.com/tpe28601/script-editor) | 拖曳區塊組合腳本，匯出選單版或視窗版 `.bat` | [文件](https://tpe28601.github.io/Dev-Toolbox/script-editor) |
| [Key Manager](https://github.com/tpe28601/key-manager) | SSH、GPG 金鑰與 Git 簽章管理 | [文件](https://tpe28601.github.io/Dev-Toolbox/key-manager) |
| [Agents Cfg Manager](https://github.com/tpe28601/cfg-manager) | AI agent 設定檔打包、還原與部署 | [文件](https://tpe28601.github.io/Dev-Toolbox/cfg-manager) |

也可以匯入含有 `tool.json` 的本機工具，或把常用網站加進側欄。

## 需求

- Windows 10 或 11，Windows PowerShell 5.1。
- 選配：Git for Windows。各工具的需求見它們的文件。

## 安裝與更新

到 [Releases](https://github.com/tpe28601/Dev-Toolbox/releases/latest) 下載 `dev-toolbox-X.Y.Z.zip`，解壓後執行 `Open-Web.bat`。有新版時 Hub 會顯示更新按鈕，不需要 Git。

從原始碼安裝（會一併下載所有工具）：

```bat
git clone https://github.com/tpe28601/Dev-Toolbox.git
cd Dev-Toolbox
Setup.bat
```

## 快速開始

1. 執行 `Open-Web.bat`，Hub 會在背景啟動並開啟畫面（預設 port 8700），右下角通知區有圖示。
2. 到「管理工具」安裝需要的工具。
3. 從側欄選工具，按「啟動這個工具」。

要停止時在啟動視窗按 `Ctrl+C`。命令列用 `Run-Hub.bat`，例如 `Run-Hub.bat list` 和 `Run-Hub.bat doctor`。

## 文件

- [安裝 Hub](https://tpe28601.github.io/Dev-Toolbox/start)、[第一次啟動](https://tpe28601.github.io/Dev-Toolbox/guide/first-run)、[更新工具](https://tpe28601.github.io/Dev-Toolbox/guide/update)、[常見問題](https://tpe28601.github.io/Dev-Toolbox/guide/faq)
- 開發參考：[工具規格](spec/TOOL-SPEC.md)、[Hub 開發與發布](hub/README.md)、[README 規格](https://tpe28601.github.io/Dev-Toolbox/format)

## 資料存放位置

設定和工具資料在 `%LOCALAPPDATA%\DevToolbox\<工具 id>\`，不在程式資料夾。repo 的目錄：

```text
hub/      Hub 本身              ui-kit/   共用樣式正本
tools/    工具（Git submodule）  spec/     工具規格與 JSON Schema
docs/     文件網站（VitePress）
```

## 開發與測試

- 共用樣式只改 `ui-kit/`，再執行 `ui-kit\Sync-UiKit.ps1` 同步到各工具，並在各 submodule 分別 commit。
- commit 前執行 `gitleaks git`。公司專用關鍵字放在 `.gitleaks.local.toml`，不進 repo。
- 文件網站：在 `docs` 執行 `npm ci`，再執行 `npm run docs:build`。

## 授權

MIT，見 [LICENSE](LICENSE)。
