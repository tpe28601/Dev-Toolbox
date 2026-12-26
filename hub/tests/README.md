# Hub 測試

需要 Windows、Python 3.11 以上和 Windows PowerShell 5.1；`update_test.py ui` 另外需要 Node.js 22 以上和 Microsoft Edge。

所有測試都用複製到 `%TEMP%\hubtest*` 的 Hub、假工具和假的 GitHub，不會碰到正在使用的 Hub、工具與資料。資料夾已存在時 `hub_test.py` 和 `update_test.py` 會直接停止，請先確認內容再刪除。

| 指令（在 repo 根目錄執行） | 內容 |
| --- | --- |
| `python hub\tests\security_test.py` | 來源檢查：其他網頁不能操作 Hub |
| `python hub\tests\responsive_test.py` | 等工具、Python 或刪除檔案時，Hub 照常回應 |
| `python hub\tests\unanswered_test.py` | 在 Hub 外啟動的工具沒有回應時，不刪除資料、不換版本 |
| `python hub\tests\start_error_test.py` | 啟動失敗的原因會留著，直到再次啟動 |
| `python hub\tests\recovery_test.py` | 安裝或更新 Hub 到一半中斷後的復原（會執行 `interrupted-update.ps1`） |
| `python hub\tests\hub_test.py` | 啟動、切換版本、全部更新、通知、重設、更新 Hub；也會執行其他 `.ps1` |
| `python hub\tests\update_test.py <項目> <repo>` | 背景安裝與取消；項目是 `activity`、`download`、`extract`、`batch`、`hubself`、`ui` |
| `python hub\tests\soak_test.py --minutes 120 --kills 100` | 長時間反覆操作，看記憶體、控制代碼和回應時間；安裝時隨機強制結束 Hub，看能不能復原 |
| `python hub\tests\upgrade_test.py <舊版 ZIP> <新版 ZIP>` | 用真的套件更新 Hub，發版前對每個要支援的舊版各跑一次 |
| `python hub\tests\download_stall_test.py <repo>` | 下載停住時會自己逾時（只列出結果，要自己看） |

這些測試可以同時執行。最後一行 `FAILED: []` 或 `OK` 代表通過。
