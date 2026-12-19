# AI 操作（MCP）

`Run-MCP.bat` 是 stdio MCP server，AI 可以透過它看 log、看畫面和操作 SUT。服務沒在執行時會自動啟動，AI 用戶端斷線也不影響正在進行的收集。

## 連接 AI 用戶端

把範例路徑換成你的 KVM Scope 資料夾。

Claude Code，專案根目錄的 `.mcp.json`：

```json
{
  "mcpServers": {
    "kvm-scope": {
      "command": "C:\\tools\\KVM-Scope\\Run-MCP.bat"
    }
  }
}
```

Codex，`~/.codex/config.toml`：

```toml
[mcp_servers.kvm-scope]
command = "C:\\tools\\KVM-Scope\\Run-MCP.bat"
```

OpenCode 的寫法和指定 Python 的方式見 [MCP 用戶端設定](https://github.com/tpe28601/kvm-scope/blob/main/docs/mcp-setup.md)。給 AI 看的操作手冊是 [SKILL.md](https://github.com/tpe28601/kvm-scope/blob/main/skills/sut-driving/SKILL.md)。

## 開放權限

每台 SUT 的 AI 權限預設是「只讀」：

| 權限 | AI 可以做的事 |
| --- | --- |
| 只讀 | 看 log 和畫面、錄影、讀寫記憶 |
| 可操作 | 再加上送 Console 指令、鍵盤滑鼠、BIOS 導航和網路喚醒 |

在「設定」的 SUT 清單，從「AI 權限」欄修改。權限只能由你在這台電腦上改，AI 沒有開權限或關服務的工具。

<Shot file="kvm-scope/mcp-1.png" alt="SUT 清單的 AI 權限欄" />

AI 的每次工具呼叫都會記錄，在「紀錄 › AI 活動」查看。

## BIOS 防呆

有些圖形化 Setup 按 Esc 會直接重開機，按 F10 會存檔，所以服務會擋下 AI 的危險按鍵：

- 畫面是 BIOS Setup 時，AI 不能按 Esc、F10 和 Ctrl+Alt+Delete，請你自己按。看不出是不是 BIOS 時也會擋，例如畫面沒開或 OCR 沒裝。
- AI 連續 5 次操作後畫面都沒變，就停下它的鍵鼠操作。工作台會出現提示，按「讓 AI 繼續」或自己開始操作後才放行。

防呆只管 AI，你在網頁上按鍵不受影響。每台 SUT 可以在編輯視窗關掉防呆、改要擋的鍵，或把次數改成 3、10 或不檢查。

<Shot file="kvm-scope/mcp-2.png" alt="編輯 SUT：AI 在 BIOS Setup 的防呆" />

目前還不會擋下用滑鼠點「APPLY CHANGES」，開放操作權限時請留意。

## 工具分組

完整清單和參數用 `Run-CLI.bat tools` 查看。

| 分組 | 工具 |
| --- | --- |
| 服務與序列埠 | `service_status` `list_ports` `diag_memory` |
| SUT | `list_suts` `get_sut` `register_sut` `update_sut` `remove_sut` `wake_sut` |
| 收集 | `start_log_capture` `start_console_capture` `stop_capture` `list_captures` `capture_status` `list_sessions` |
| 查詢 log | `tail_log` `read_log_range` `search_log` `log_stats` `compare_sessions` `verify_session` `export_log` |
| Console | `console_status` `console_send` |
| 背景工作 | `wait_for_log` `get_task` `cancel_task` `list_tasks` `get_events` |
| 畫面 | `list_video_devices` `open_video_device` `close_video_device` `video_status` `capture_frame` `record_screen` |
| 畫面文字與解析 | `read_screen_text` `wait_for_text` `read_screen` |
| BIOS Setup | `bios_goto` `bios_read_page` `bios_set` `bios_map_build` |
| 鍵盤滑鼠 | `hid_status` `hid_key` `hid_type` `hid_mouse` `hid_actions` `click_at` |
| 知識庫 | `find_howto` `read_howto` |
| 記憶 | `memory_brief` `get_session_state` `update_session_state` `search_memory` `get_device_profile` `get_ui_map` `save_observation` `save_verified_procedure` `list_procedures` `invalidate_memory` |
| 記憶專案（唯讀） | `get_current_project` `list_projects` |

## 任務進度與記憶

AI 可以記下目標、進度和驗證過的步驟，中斷後再接續。在「記憶」分頁可以看到進行中的任務，也可以搜尋內容。

- 記憶依專案分開。新增和切換專案只能在網頁上做，AI 不能自己切換。
- 匯出和匯入用網頁的「管理」，或 CLI 的 `memory-export`、`memory-import`。
- 記憶是歷史資料，重用前要先核對目前的裝置和畫面。匯入的內容會標示來源。
- 記憶封包可能含有你的測試內容，分享前先檢查。

## 知識庫

內建 UEFI Shell、Windows 和 Linux 指令說明，每個指令標明只讀、改設定或清資料。不能公開的工具說明放在資料夾的 `knowledge\`，格式見 [_template.md](https://github.com/tpe28601/kvm-scope/blob/main/knowledge/_template.md)，AI 一樣找得到，不必重開服務。

## 疑難排解

| 狀況 | 處理 |
| --- | --- |
| `PERMISSION_DENIED` | SUT 的 AI 權限是「只讀」，由你在網頁上改 |
| `BIOS_KEY_BLOCKED` | 防呆擋下按鍵，由你自己按 |
| `SCREEN_NOT_CHANGING` | AI 連續操作沒有效果。看過畫面後按「讓 AI 繼續」 |
| AI 說已按鍵，SUT 沒反應 | 看 `hid_status` 的 `backend`，`fake` 代表模擬裝置 |
| `FRAME_NOT_READY`、`VIDEO_DEVICE_LOST` | 檢查 HDMI 訊號和接線 |
| `MEM_GUARD` | 服務的記憶體用量異常，暫停新工作。看「設定 › 診斷」，通常重新啟動服務即可 |
| 服務無法啟動 | 手動執行 `Run-Service.bat` 看錯誤訊息 |
