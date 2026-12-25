# Hub 測試

需要 Windows、Python 3.11 以上和 Windows PowerShell 5.1；`update_test.py ui` 另外需要 Node.js 22 以上和 Microsoft Edge。

所有測試都用複製到 `%TEMP%\hubtest*` 的 Hub、假工具和假的 GitHub，不會碰到正在使用的 Hub、工具與資料。資料夾已存在時 `hub_test.py` 和 `update_test.py` 會直接停止，請先確認內容再刪除。

| 指令（在 repo 根目錄執行） | 內容 |
| --- | --- |
| `python hub\tests\security_test.py` | 來源檢查：其他網頁不能操作 Hub |
| `python hub\tests\unanswered_test.py` | 在 Hub 外啟動的工具沒有回應時，不刪除資料、不換版本 |
| `python hub\tests\hub_test.py` | 啟動、切換版本、全部更新、通知、重設、更新 Hub；也會執行這個資料夾的 `.ps1` |
| `python hub\tests\update_test.py <項目> <repo>` | 背景安裝與取消；項目是 `activity`、`download`、`extract`、`batch`、`hubself`、`ui` |
| `python hub\tests\download_stall_test.py <repo>` | 下載停住時會自己逾時（只列出結果，要自己看） |

前兩個和每一種 `update_test.py` 可以同時執行。最後一行 `FAILED: []` 或 `OK` 代表通過。
