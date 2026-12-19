# 名詞表

| 名詞 | 說明 |
| --- | --- |
| SUT | System Under Test，受測機。被觀察、操作或測試的那台電腦，和執行 Dev-Toolbox 的電腦是兩台機器 |
| Hub | Dev-Toolbox 的主控台，負責安裝、啟動和更新工具 |
| 完整版／輕量版 | 完整版 ZIP 自帶 Python；輕量版（檔名有 `-lite`）使用電腦上的 Python |
| port | 工具網頁使用的連接埠，例如 `127.0.0.1:8700` 的 8700 |
| UART log | 主機板序列埠輸出的文字紀錄，常用來看開機過程 |
| Serial Console | 經由序列埠和 SUT 互動的文字介面 |
| HID | 鍵盤、滑鼠這類輸入裝置。KVM Scope 用 CH9329 模組模擬 |
| CH9329 | 把序列埠指令轉成 USB 鍵盤滑鼠的晶片 |
| UVC | USB 影像裝置的標準。HDMI 擷取卡支援 UVC 就不必裝專用驅動 |
| 鮑率 | 序列埠的傳輸速度，兩端要一致 |
| OCR | 從畫面辨識文字 |
| MCP | Model Context Protocol，讓 AI 用戶端呼叫本機工具的介面 |
| Recipe | Build Runner 的建置流程，由一連串步驟組成 |
| Workspace | 登錄在 Build Runner 的本機專案資料夾 |
| 產出物 | 建置後要收集、改名或打包的檔案 |
| SEC／PEI／DXE／BDS | UEFI BIOS 開機的各個階段，依序執行 |
| SMM | 系統管理模式，BIOS 在作業系統之外執行的模式 |
| ref | Git 的分支、標籤和遠端追蹤分支等名稱 |
| worktree | 同一個 Git repo 的另一個工作資料夾，可以同時簽出不同分支 |
| HLK | Windows Hardware Lab Kit，Windows 硬體相容性測試工具 |
