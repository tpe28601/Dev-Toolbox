# 安裝 Hub

Hub 是 Dev-Toolbox 的入口：安裝、啟動、停止和更新各個工具都在同一個網頁上完成。每個工具也可以不裝 Hub，單獨使用。

<Shot file="hub/overview-1.png" alt="Hub 總覽：工具卡與最近的工作" />

## 需求

- Windows 10 或 11。
- Windows PowerShell 5.1（Windows 內建）。
- 從 Hub 安裝和更新工具時要能連到 GitHub。
- 選配：Git for Windows。Git Ref Manager、Key Manager 和從原始碼安裝時會用到。

Python 工具的完整版自帶 Python，不必另外安裝，見[更新工具](/guide/update)。

## 下載 ZIP 安裝

1. 到 [GitHub Releases](https://github.com/tpe28601/Dev-Toolbox/releases/latest) 下載 `dev-toolbox-X.Y.Z.zip`。不要下載 GitHub 自動產生的 Source code。
2. 解壓縮全部檔案到可以寫入的資料夾。
3. 雙擊 `Open-Web.bat`，Hub 會在背景啟動並開啟畫面。

Hub 預設不含任何工具，接著看[第一次啟動](/guide/first-run)。

## 從原始碼安裝

```bat
git clone https://github.com/tpe28601/Dev-Toolbox.git
cd Dev-Toolbox
Setup.bat
```

`Setup.bat` 會下載所有官方工具（Git submodule）並檢查環境。已經有 clone 時，在同一個資料夾重新執行即可。

## 只裝單一工具

到該工具的 Releases 頁下載 ZIP，解壓後執行它自己的啟動檔。各工具的下載連結見[版本對照](/versions)，啟動檔名稱寫在各工具的文件頁。
