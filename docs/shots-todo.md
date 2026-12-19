# 需要實機拍的截圖

這份清單給維護者看，不會出現在網站。其他截圖由 `npm run shots` 自動產生。

拍攝規則：

- 視窗 1440×900、淺色、預設風格「液態玻璃・輕量」，存成 PNG，每張 300 KB 以內。
- SUT 停在 UEFI Shell 或公版畫面，不要拍公司的 BIOS Setup。SUT 名稱用 `Sample Platform 1`。
- 存檔前檢查畫面沒有公司名稱、平台名稱、內部路徑、IP、MAC、序號。
- 檔案放進 `docs/public/shots/` 對應的位置，頁面就會自動換上，再把那一列從這裡刪掉。

| 檔名 | 停在哪個畫面 | 要框出什麼 |
| --- | --- | --- |
| `kvm-scope/hardware-3.png` | 工作台按「影像設定」，選好擷取卡 | 裝置、格式、解析度、fps 四個欄位。裝置名稱若含序號先遮掉 |
| `kvm-scope/hid-2.png` | 設定 › 鍵盤滑鼠，後端是 CH9329，按過一次「重設晶片」 | 「重設晶片」「重開序列埠」兩顆按鈕和下方的恢復紀錄 |
| `kvm-scope/bios-1.png` | 工作台開著公版 Setup 畫面，右側切到「畫面解析」並讀取一次 | 右側的頁面名稱、選項與目前值。需要先裝 OCR |
| `kvm-scope/ocr-2.png` | 工作台開著 UEFI Shell，執行 `ver`，按「畫面轉文字」框選輸出 | 辨識結果視窗。需要先裝 OCR |
| `kvm-scope/recording-1.png` | 工作台開著 UEFI Shell，正在錄影 | 控制列上的錄影狀態與時間 |

`kvm-scope/control-1.png` 目前是模擬模式、畫面區是黑的。有實機時可以換成開著 UEFI Shell 的操作畫面。換過之後重跑 `npm run shots -- kvm-scope` 會蓋掉它。
