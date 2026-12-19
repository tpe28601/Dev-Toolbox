# 常見問題

## 瀏覽器連不上 Hub 或工具

看啟動視窗是否還開著，再用視窗裡 `READY` 那一行的網址。預設 port 被占用時會自動換一個。

## 顯示「存取被拒」或 port 無法使用

Windows 可能保留了這個 port，常見於安裝 Hyper-V、WSL 或 Docker 的電腦。查看保留範圍：

```powershell
netsh interface ipv4 show excludedportrange protocol=tcp
```

不指定 port 時，工具會自動改用其他 port。

## 找不到 Python

安裝 Python 3.11 以上，或改用完整版 ZIP。已經安裝但找不到時，到「設定 › Python 直譯器」填入 `python.exe` 的完整路徑並按「檢查」，或設定環境變數 `DEVTOOLBOX_PYTHON`。Microsoft Store 的 `python` 捷徑不算。

## 裝好的工具沒有出現

到「管理工具」確認「顯示在 Hub」是打開的。

## 更新後畫面沒變

在瀏覽器按 `Ctrl+F5`。仍然是舊版時，停止工具再重新啟動。

## Ctrl+K 沒有反應

焦點在嵌入的工具裡。點一下 Hub 的側欄再按。

## 服務會不會對外開放

不會。Hub 和所有工具都只綁定 `127.0.0.1`，並會檢查請求來源，其他網站的網頁無法操作它們。

## 換電腦要帶走什麼

複製整個 Dev-Toolbox 資料夾和 `%LOCALAPPDATA%\DevToolbox`。也可以用工具自己的匯出功能，例如 Build Runner 的設定包、Script Editor 的區塊包和 KVM Scope 的記憶封包。
