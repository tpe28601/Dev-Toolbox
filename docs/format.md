# README 規格

Hub 和 8 個官方工具的 README 使用同一份範本。README 讓人在一分鐘內知道這是什麼、怎麼開始；操作細節放在文件站。

## 分工

| 內容 | README | 文件站 |
| --- | --- | --- |
| 一句話說明、功能摘要、需求 | 有 | 有，寫得更完整 |
| 安裝與第一次使用 | 最短步驟 | 完整步驟和截圖 |
| 畫面操作、設定、完整 CLI 參數、MCP 設定 | 只放連結 | 有 |
| 已知限制、疑難排解、專案結構 | 只放連結 | 有 |
| 開發和測試指令 | 有 | 需要時補充 |
| 版本變更 | 連到 `CHANGELOG.md` | 連到 `CHANGELOG.md` |

## 範本

二級標題的名稱和順序固定，全文 80 行以內。

```md
# 工具名稱

一句話說明這個工具做什麼。

[文件](https://tpe28601.github.io/Dev-Toolbox/…) · [下載最新版](…/releases/latest) · [CHANGELOG](CHANGELOG.md)

![工具名稱主畫面](https://tpe28601.github.io/Dev-Toolbox/shots/…/….png)

## 功能
## 需求
## 安裝與更新
## 快速開始
## 文件
## 資料存放位置
## 開發與測試
## 授權
```

Hub 的 README 用同一組標題，差別在「功能」是 8 個工具的一覽表，「資料存放位置」是目錄說明。

## 寫法

- 不寫死版號。需要版本時連到 Releases 或[版本對照](/versions)。
- 被測試或操作的電腦一律寫 SUT，第一次出現時說明是受測機。
- 按鈕和頁面名稱照畫面上的文字寫，用「」標示；路徑用「設定 › 外觀」。
- 範例使用假名，例如 OEM、OemPkg、Sample Platform、`C:\src\sample`。
- 不寫內部網址、內部路徑、客戶或專案名稱、真實金鑰和區網 IP。

## 檢查

在 `docs` 資料夾執行：

```powershell
npm run check
powershell -NoProfile -ExecutionPolicy Bypass -File .\check-private.ps1
```

`npm run check` 檢查用語、連結、圖片和 README 標題，GitHub Actions 也會執行。`check-private.ps1` 用你電腦上的關鍵字清單掃描，只在本機使用。
