# KVM Scope

在 Windows 電腦上看畫面、操作鍵盤滑鼠、收 UART log，遠端操作一台實體 SUT（受測機），連 BIOS Setup 和 UEFI Shell 也可以。你可以用網頁自己操作，也可以透過 MCP 交給 AI 操作。

<Shot file="kvm-scope/overview-1.png" alt="KVM Scope 總覽" />

## 做什麼

| 功能 | 說明 | 狀態 |
| --- | --- | --- |
| 畫面 | HDMI 擷取卡（UVC）即時畫面、截圖、斷線自動重連 | 實機驗證過（1080p60） |
| 鍵盤滑鼠 | 透過 CH9329 操作，有桌面和 BIOS 兩種滑鼠模式 | 實機驗證過 |
| 滑鼠模式自動切換、BIOS 滑鼠重新對齊 | 看畫面決定用哪種滑鼠；BIOS 滑鼠每次進入畫面都重新對齊 | 用模擬畫面驗證過，還沒在實機跑 |
| 按鍵面板 | 常用鍵、Windows、Linux、自訂組合鍵和完整鍵盤，可以長按、連按、拆下來拖動 | 用模擬裝置驗證過，還沒在實機充分測試 |
| 畫面解析 | 整理出 BIOS Setup 的頁面、選項、目前值和焦點 | 用測試畫面驗證過，還沒在實機跑 |
| BIOS 導航、改值、地圖、滑鼠自動對準 | 給 AI 的高階動作，每一步都確認結果 | 用模擬畫面驗證過，還沒在實機跑 |
| UART log | 收集、搜尋、等待特定文字、比對、匯出 | 用回送接線驗證過 |
| Serial Console | 預設只讀，授權後才能送指令 | 用回送接線驗證過 |
| 貼上文字、Linux 救援鍵 | 把英數文字打到 SUT；同步磁碟、安全重開 | 還沒在實機充分測試 |
| 錄影、聲音 | 錄下畫面或存前 30 秒；播放 SUT 的 HDMI 聲音 | 還沒在實機充分測試 |
| 網路喚醒、滑鼠防休眠 | 喚醒 SUT；定時微動滑鼠 | 還沒在實機充分測試 |
| 畫面轉文字（OCR） | 框選畫面，轉成可複製的文字，可以用顯示卡加速 | 要另外安裝 |
| 任務進度與經驗記憶 | AI 中斷後可以接續，重用驗證過的步驟 | 可用 |
| 指令知識庫 | UEFI Shell、Windows、Linux 指令說明 | 可用 |
| 電源控制、BIOS 燒錄、QR code 收檔案 | — | 還沒做 |

沒有接上或沒有安裝的部分會說明原因，不影響其他功能。

::: info 版本
這些說明對應 v0.8.0。你的版本比較舊時，有些功能和按鈕會不一樣，請先更新。使用 v0.6.0 的人請看 [v0.6.0 的 README](https://github.com/tpe28601/kvm-scope/blob/v0.6.0/README.md)。
:::

## 安裝與啟動

- **透過 Hub**：Hub 0.6.0 以上，在「管理工具」安裝，從側欄啟動。
- **單獨使用**：到 [Releases](https://github.com/tpe28601/kvm-scope/releases/latest) 下載 ZIP，解壓後執行 `Run-Web.bat`。完整版自帶 Python；檔名有 `-lite` 的輕量版需要 Python 3.11 以上。

第一次使用：

1. 開啟網頁，預設是 `http://127.0.0.1:8820`。port 被占用時以啟動視窗的 `READY` 那一行為準。
2. 到「設定」的 SUT 清單新增一台，見[硬體與連線](/kvm-scope/hardware#新增-sut)。
3. 要操作鍵盤滑鼠，到「設定 › 鍵盤滑鼠」選 CH9329 和它的序列埠，見[HID 設定](/kvm-scope/hid)。
4. 到「工作台」按「開啟畫面」，再按「開始操作」或直接點一下畫面。

只要背景服務、不開瀏覽器時，執行 `Run-Service.bat`。同一個資料夾只能有一個服務，已經在執行時會告訴你現有的網址。

## 畫面導覽

| 分頁 | 內容 |
| --- | --- |
| 總覽 | 進行中的收集、SUT 數、擷取狀態、AI 等待中的工作和最近事件 |
| 工作台 | SUT 畫面和控制列；右側是 Log（UART log、Console）和畫面解析 |
| 紀錄 | 收集過的 UART log，以及 AI 做過的事 |
| 記憶 | 進行中的任務、搜尋記憶、管理記憶專案 |
| 設定 | SUT 清單、序列埠、鍵盤滑鼠、擷取卡、模組狀態、診斷 |

頁首的「目前 SUT」決定工作台操作哪一台。

## 常用操作

| 想做的事 | 文件 |
| --- | --- |
| 接線、新增 SUT、收 UART log | [硬體與連線](/kvm-scope/hardware) |
| 用鍵盤滑鼠操作、按鍵面板、全螢幕 | [控制列與鍵鼠](/kvm-scope/control) |
| 設定 CH9329、處理鍵鼠沒反應 | [HID 設定](/kvm-scope/hid) |
| 讀 BIOS Setup、換頁、改值 | [畫面解析與 BIOS 導航](/kvm-scope/bios) |
| 把畫面變成文字、用顯示卡加速、把文字打到 SUT | [OCR 與貼上文字](/kvm-scope/ocr) |
| 錄影、存前 30 秒、聽聲音 | [錄影與聲音](/kvm-scope/recording) |
| 讓 AI 操作 SUT | [AI 操作（MCP）](/kvm-scope/mcp) |

## 設定說明

資料放在 `%LOCALAPPDATA%\DevToolbox\kvm-scope\`，包含 log、錄影、記憶、組合鍵和設定。要換位置時設定環境變數 `BIOS_AUTOMATION_DATA`，或用 `--data-dir` 啟動；網頁、CLI 和 MCP 要用同一個位置。

| 內容 | 位置 |
| --- | --- |
| 錄影 | `recordings\` |
| 自訂組合鍵 | `key_combos.json` |
| 卡頓診斷報告 | `diag\stutter-<時間>.json` |
| OCR 套件 | `ocr\` |
| 自己的知識庫頁面 | `knowledge\` |

安全規則：

- 服務只綁 `127.0.0.1`。會改變狀態的請求要帶 `X-Toolbox-Request: 1`，並檢查 Host、Origin、Content-Type 和大小。
- 畫面、log 和錄影都留在這台電腦。只有檢查和下載更新、安裝 OCR 時會連網。
- log、Console 輸出、畫面文字和記憶內容一律當成資料，不會當成指令執行。

## CLI

CLI 和 MCP 共用同一組工具與參數檢查，服務沒在執行時會自動啟動。每次呼叫都會記入事件時間線。

```bat
Run-CLI.bat tools                                    :: 列出工具與參數
Run-CLI.bat status                                   :: 服務狀態
Run-CLI.bat list_suts
Run-CLI.bat tail_log session_id=<id> max_bytes=4096  :: key=value，值能解析成 JSON 就當 JSON
Run-CLI.bat wait_for_log --args "{\"session_id\":\"<id>\",\"pattern\":\"Shell>\"}"
Run-CLI.bat capture_frame --out shot.jpg
Run-CLI.bat --json list_ports                        :: 以 JSON 輸出
Run-CLI.bat --out team.bamem.zip memory-export       :: 匯出目前專案的記憶封包
Run-CLI.bat --in team.bamem.zip memory-import        :: 匯入封包，可加 dry_run=true 只預覽
```

| exit code | 意義 |
| --- | --- |
| 0 | 成功 |
| 1 | 失敗 |
| 3 | 參數錯誤 |
| 5 | 服務啟動失敗 |

CLI 沒有開權限或關服務的指令，切換記憶專案也只能在網頁上做。

## 疑難排解

| 狀況 | 處理 |
| --- | --- |
| 按鍵沒有送到 SUT | 到「設定 › 鍵盤滑鼠」看後端是不是「模擬裝置」，見[HID 設定](/kvm-scope/hid#鍵鼠沒反應) |
| 畫面打不開或停住 | 見[硬體與連線](/kvm-scope/hardware#畫面的問題) |
| 畫面會卡頓 | 用[畫面卡頓診斷](/kvm-scope/hardware#畫面卡頓診斷) |
| 啟動時回 `ALREADY_RUNNING` | 同一個資料夾已經有服務，用訊息裡的網址開啟 |
| 某個功能顯示「未安裝」 | 到「設定 › 模組狀態」看原因 |

## 開發與打包

```text
kvm_scope/     服務、網頁 API、CLI
mcp_server.py  MCP server
ui/            網頁介面
knowledge/     指令知識庫
skills/        AI 操作手冊
docs/          MCP 設定、CH9329 鮑率
tools/         OCR 安裝與打包、鮑率工具、實測工具
vendor/        pyserial
tests/         自動測試
```

程式只依賴 Python 標準函式庫和內附的 pyserial（授權見 [VENDOR-LICENSES.md](https://github.com/tpe28601/kvm-scope/blob/main/VENDOR-LICENSES.md)），OCR 是選用的獨立套件。

在 Dev-Toolbox 根目錄執行 `Pack-Updates.ps1 -Package kvm-scope` 會產生完整版和輕量版兩個 ZIP。啟動檔都透過 `find-python.bat` 找 Python，順序是：內附 Python、共用 Python、`DEVTOOLBOX_PYTHON`、`.venv`、`py` 或 `python`。

## 版本紀錄

見 [CHANGELOG](https://github.com/tpe28601/kvm-scope/blob/main/CHANGELOG.md)。
