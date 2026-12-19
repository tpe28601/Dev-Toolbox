# 版本對照

這張表列出 Hub 搭配的工具版本，每次建置網站時從各工具的 `tool.json` 產生。

<!--@include: ./_generated/versions.md-->

## 看懂這張表

- 「版本」是 Hub 原始碼目前搭配的版本。單獨發布的新版可能比較新，以 Releases 為準。
- Hub 的 ZIP 不含工具。在「管理工具」安裝時，Hub 會選最新的相容版本。
- 「預設 port」被占用時工具會自動換一個，以啟動視窗的 `READY` 那一行為準。
- 執行環境寫 Python 的工具，完整版 ZIP 自帶 Python，見[更新工具](/guide/update)。HLK Viewer 和 Script Editor 由 PowerShell 啟動，但也需要 Python 3。
