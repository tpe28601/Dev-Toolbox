# OCR 與貼上文字

## 安裝 OCR

OCR 是選用的套件，裝好後不需要網路。

1. 到「設定 › 模組狀態」，在「畫面文字辨識（OCR）」按「安裝…」。
2. 選安裝方式：
   - **線上安裝**：從 GitHub 下載，約 108 MB。
   - **離線安裝**：先在別台電腦下載 ZIP（視窗裡可以複製連結），帶過來後選這個檔案。
3. 按「安裝」。可以關掉視窗，安裝會在背景繼續。

<Shot file="kvm-scope/ocr-1.png" alt="安裝畫面文字辨識（OCR）" />

裝好約佔 280 MB，放在 KVM Scope 的資料夾底下。套件自帶 Python，不會動到你的 Python，也不需要系統管理員。KVM Scope 會核對檔案的 SHA-256，並讀一張測試圖，通過才啟用。

移除或更新在同一列的「管理」。從 0.6.0 升級時，原本裝好的 OCR 可以繼續用。

### 用指令安裝

輕量版請把 `runtime\python\python.exe` 換成 `py -3`：

```powershell
runtime\python\python.exe tools\setup_ocr.py                 # 線上
runtime\python\python.exe tools\setup_ocr.py --zip <ZIP 檔>  # 離線
runtime\python\python.exe tools\setup_ocr.py --remove        # 移除
```

## 畫面轉文字

1. 在工作台按「畫面轉文字」。
2. 在畫面上拉一個框。選取時鍵盤滑鼠不會送到 SUT，按 Esc 取消。
3. 在結果視窗修改文字，按「複製」。

<Shot file="kvm-scope/ocr-2.png" alt="框選畫面後的辨識結果" />

::: warning
OCR 容易混淆 0 和 O、1 和 l 和 I，也可能少空格。序號、金鑰和指令請對照畫面。
:::

## 貼上文字

把一段文字當成鍵盤打到 SUT：

1. 先把 SUT 切到英文輸入，並點好要輸入的位置。
2. 按「貼上文字」，填入內容，按「開始輸入」。
3. 要中途停止，按「全部放開」。

<Shot file="kvm-scope/ocr-3.png" alt="貼上文字" />

只能打英文、數字和半形符號，最多 4096 個字，換行會送出 Enter。打不出來的字會先擋下。

## 安裝失敗

| 狀況 | 處理 |
| --- | --- |
| 下載中斷 | 再按一次安裝，會從中斷的地方繼續 |
| 檔案核對失敗 | 重新下載 ZIP。不要重新壓縮或改內容 |
| 這台電腦不能上網 | 用離線安裝 |

安裝失敗或取消時，原本的 OCR 不受影響。
