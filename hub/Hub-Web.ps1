# Dev-Toolbox Hub - 本機 Web 主控台（工具切換入口）
# 純 PowerShell（HttpListener／http.sys），不需要管理者權限。只綁 127.0.0.1。
# 職責：列出 tools\ 下符合 TOOL-SPEC 的工具、啟動／停止它們的 Web 服務、
#       前端用 iframe 在同一視窗切換工具畫面。
# 用法： .\Hub-Web.ps1 [-Port 8700] [-OpenBrowser] [-Force] [-DataDir <路徑>]
# 啟動成功時 stdout 印出一行：READY http://127.0.0.1:<port>（TOOL-SPEC 第 5 節）
# 沒指定 -Port 時：8700 起往上找 20 個，都不行就請系統配一個空的 port。
# 單實例：啟動前先掃 port 範圍，發現既有 Hub 就直接開瀏覽器到舊實例並結束（exit 0）；
#         加 -Force 可跳過偵測、強制再開一個實例（除錯用）。

param(
    [int]$Port = 8700,
    [switch]$OpenBrowser,
    [switch]$Force,
    [string]$DataDir,
    [string]$InstallationRoot,
    [int]$TakeOverPort    # 更新 Hub 時用：先在別的 port 啟動，等舊 Hub 結束後接手它的 port
)
$script:PortExplicit = $PSBoundParameters.ContainsKey('Port')

$ErrorActionPreference = 'Stop'
$script:HubRoot = Split-Path $PSScriptRoot -Parent
$script:UiDir = Join-Path $PSScriptRoot 'ui'
$script:KitDir = Join-Path $HubRoot 'ui-kit'
$script:StartedAt = Get-Date

function Read-JsonFile([string]$Path) {
    return ([System.IO.File]::ReadAllText($Path) | ConvertFrom-Json)
}

$script:HubManifest = Read-JsonFile (Join-Path $HubRoot 'tool.json')
. (Join-Path $PSScriptRoot 'Tool-Updates.ps1')
. (Join-Path $PSScriptRoot 'Hub-Installation.ps1')
. (Join-Path $PSScriptRoot 'Hub-Window.ps1')
. (Join-Path $PSScriptRoot 'Tool-Jobs.ps1')

# ---------------- 資料夾（TOOL-SPEC 第 6 節：--data-dir > DEVTOOLBOX_DATA > LOCALAPPDATA） ----------------
function Resolve-HubDataDir([string]$Override) {
    if ($Override) { return [System.IO.Path]::GetFullPath($Override) }
    if ($env:DEVTOOLBOX_DATA) { return (Join-Path $env:DEVTOOLBOX_DATA 'dev-toolbox-hub') }
    if ($env:LOCALAPPDATA) { return (Join-Path $env:LOCALAPPDATA 'DevToolbox\dev-toolbox-hub') }
    return (Join-Path $env:TEMP 'DevToolbox\dev-toolbox-hub')
}
$script:DataDir = Resolve-HubDataDir $DataDir
if (-not $InstallationRoot) { $InstallationRoot = $HubRoot }
$script:HubLibraryStore = Get-HubLegacyStore $InstallationRoot (Resolve-HubDataDir '')
$script:ToolUpdateStore = Get-HubUpdateStore $InstallationRoot $script:HubLibraryStore $HubRoot
# library.json 與自訂圖示：有指定 -DataDir 時跟著 DataDir（測試或另一份設定），沒指定時維持原本位置
$script:HubLibraryDataStore = if ($DataDir) { Get-HubLegacyStore $InstallationRoot $script:DataDir } else { $script:HubLibraryStore }
$script:ToolUpdateOffers = @{}
$script:ToolPickOffers = @{}     # 使用者在版本清單選的版本，和一般更新分開記
# 上次更新 Hub 到一半中斷時，先改回原本的版本。READY 之前不能輸出文字
$activeHub = Resolve-ActiveHub $ToolUpdateStore $InstallationRoot $HubRoot $script:HubManifest.version
$script:HubRepair = $activeHub.Repair
$activeHubDir = $activeHub.Dir
if ($activeHubDir -ne $HubRoot) {
    $launch = @{ InstallationRoot = $InstallationRoot; DataDir = $script:DataDir; OpenBrowser = $OpenBrowser; Force = $Force }
    if ($script:PortExplicit) { $launch.Port = $Port }
    if ($TakeOverPort) { $launch.TakeOverPort = $TakeOverPort }
    & (Join-Path $activeHubDir 'hub\Hub-Web.ps1') @launch
    return
}
# An upgrade can still be running from LocalAppData during the first migration.
$script:HubRunFrom = if (($HubRoot.StartsWith($script:ToolUpdateStore.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) -or
        ($HubRoot.StartsWith($script:HubLibraryStore.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase))) { 'store' }
    elseif (Test-Path -LiteralPath (Join-Path $HubRoot '.git')) { 'git' } else { 'folder' }
foreach ($d in @($script:DataDir, (Join-Path $script:DataDir 'jobs'))) {
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d | Out-Null }
}

# ---------------- 工具清單（讀 tools\*\tool.json，與 hub.ps1 同邏輯） ----------------
. (Join-Path $PSScriptRoot 'Tool-Library.ps1')
function Get-Tools { Get-HubLibraryTools -IncludeCatalog }

# 上次安裝到一半中斷的工具，改回原本的版本。回傳 @{ notes = 要寫進記錄的說明; folders、files = 可以刪除的暫存資料夾和檔案 }
function Restore-InterruptedTools {
    $stores = @(foreach ($id in $script:OfficialToolNames.Keys) { , @($ToolUpdateStore, $id) })
    foreach ($record in (Get-ToolLibrary).imports) {
        if (-not $script:ToolReleaseRepos.ContainsKey([string]$record.id)) { continue }
        try { $stores += , @((Get-ImportedToolStore $record.path $record.id), $record.id) } catch { }
    }
    $done = @{ notes = @($script:HubRepair.unknown | ForEach-Object { "Hub 有認不出內容的備份，沒有刪除：$_" }); folders = @($script:HubRepair.leftovers) }
    foreach ($s in $stores) {
        $r = Restore-InterruptedUpdate $s[0] $s[1]
        $done.folders += @($r.leftovers)
        if ($r.upgraded) { $done.notes += "$($s[1]) 上次更新沒有完成。新版可能已經升級資料，舊版打不開，所以使用 v$($r.version)。" }
        elseif ($null -ne $r.version) { $done.notes += "$($s[1]) 上次更新沒有完成，已改用 $(if ($r.version) { "v$($r.version)" } else { '更新前的狀態' })。" }
        foreach ($path in $r.unknown) { $done.notes += "$($s[1]) 有認不出內容的備份，沒有刪除：$path" }
    }
    # 解除安裝、清除資料或清理舊版時已經移走、但沒有刪完的
    foreach ($root in @($ToolUpdateStore, (Get-ToolDataRoot)) + @($script:ToolReleaseRepos.Keys | ForEach-Object { Join-Path $ToolUpdateStore $_ })) {
        $done.folders += @(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -cmatch '^\.removed-[0-9a-f]{32}$' -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | ForEach-Object FullName)
    }
    # 下載途中被結束時留下的套件。下載最多 10 分鐘，超過 1 小時的一定不是別的 Hub 正在用的
    $done.files = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -File -Filter 'dev-toolbox-dl-*.zip' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -cmatch '^dev-toolbox-dl-[0-9a-f]{32}\.zip$' -and $_.LastWriteTime -lt (Get-Date).AddHours(-1) } | ForEach-Object FullName)
    return $done
}

# ---------------- 執行中的工具服務 ----------------
# $script:ToolProcs[id] = @{ Proc; Port; Url; OutFile; ErrFile; StartedAt; Keep; Origin }
$script:ToolProcs = @{}

# 「關閉 Hub 後工具繼續執行」：這種工具啟動時不帶 -ParentPid，Hub 關閉後仍在執行。
# 把它們記在 DataDir\running-tools.json，下次開 Hub 時接回來管理（同一個行程才接）。
$script:KeptToolsFile = Join-Path $script:DataDir 'running-tools.json'
function Save-KeptTools {
    $rows = @(foreach ($id in @($script:ToolProcs.Keys)) {
        $e = $script:ToolProcs[$id]
        if (-not $e.Keep) { continue }
        try {
            [pscustomobject]@{ id = $id; pid = [int]$e.Proc.Id; started = [string]$e.Proc.StartTime.ToUniversalTime().Ticks; port = [int]$e.Port
                origin = [string]$e.Origin; outFile = [string]$e.OutFile; errFile = [string]$e.ErrFile }
        } catch { }   # 行程剛好結束
    })
    try {
        $tmp = "$($script:KeptToolsFile).tmp"
        [System.IO.File]::WriteAllText($tmp, (ConvertTo-Json @{ tools = $rows } -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $script:KeptToolsFile -Force
    } catch { Write-Host "無法記錄執行中的工具：$($_.Exception.Message)" -ForegroundColor Yellow }
}

# 仍在執行、而且確定是同一個行程（pid＋啟動時間＋health 回報的 id）的工具
function Get-KeptTools {
    if (-not (Test-Path -LiteralPath $script:KeptToolsFile -PathType Leaf)) { return }
    try { $rows = @((Read-JsonFile $script:KeptToolsFile).tools) } catch { return }
    foreach ($r in $rows) {
        if (-not $r -or [string]$r.id -cnotmatch '^[a-z0-9]+(-[a-z0-9]+)*$' -or [int]$r.port -lt 1) { continue }
        try {
            $p = [System.Diagnostics.Process]::GetProcessById([int]$r.pid)
            if ([string]$p.StartTime.ToUniversalTime().Ticks -cne [string]$r.started) { continue }
        } catch { continue }
        $h = Invoke-ToolHttp "http://127.0.0.1:$($r.port)/api/health" 'GET' 1000
        if (-not $h -or -not $h.ok -or [string]$h.id -cne [string]$r.id) { continue }
        [pscustomobject]@{ Id = [string]$r.id; Proc = $p; Port = [int]$r.port; Origin = [string]$r.origin; OutFile = [string]$r.outFile; ErrFile = [string]$r.errFile }
    }
}
$script:ToolStarting = @{}   # 啟動中（等 READY）的工具 id，避免重複啟動

# 查系統的 TCP 監聽表判斷 port 是否有人在聽（一次查詢、快取 0.5 秒）。
# 不用「試連線」：Windows 連到沒人聽的 localhost port 會重試到逾時，每個停止中的工具都要等 250ms，
# 總覽每 3 秒輪詢一次 /api/tools 就讓 Hub 有一半時間卡在這裡。
$script:ListenCache = @{ At = [datetime]::MinValue; Ports = $null }
function Get-ListeningPorts {
    if (((Get-Date) - $script:ListenCache.At).TotalMilliseconds -lt 500 -and $script:ListenCache.Ports) { return $script:ListenCache.Ports }
    $set = New-Object 'System.Collections.Generic.HashSet[int]'
    foreach ($ep in [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()) {
        $a = $ep.Address
        if ([System.Net.IPAddress]::IsLoopback($a) -or $a.Equals([System.Net.IPAddress]::Any) -or $a.Equals([System.Net.IPAddress]::IPv6Any)) {
            [void]$set.Add($ep.Port)
        }
    }
    $script:ListenCache = @{ At = (Get-Date); Ports = $set }
    return $set
}

function Test-PortFree([int]$p) {
    try { return -not (Get-ListeningPorts).Contains($p) }
    catch {
        # 監聽表讀不到時退回試連線
        try {
            $c = New-Object System.Net.Sockets.TcpClient
            $iar = $c.BeginConnect('127.0.0.1', $p, $null, $null)
            $ok = $iar.AsyncWaitHandle.WaitOne(250, $false)
            if ($ok -and $c.Connected) { $c.Close(); return $false }
            $c.Close(); return $true
        } catch { return $true }
    }
}

function Test-VenvUsable([string]$VenvDir) {
    # .venv 可能是從別台電腦複製過來的：pyvenv.cfg 的 home 指向不存在的 Python 時不能用
    $cfg = Join-Path $VenvDir 'pyvenv.cfg'
    if (-not (Test-Path -LiteralPath (Join-Path $VenvDir 'Scripts\python.exe'))) { return $false }
    if (-not (Test-Path -LiteralPath $cfg)) { return $false }
    $hit = Select-String -LiteralPath $cfg -Pattern '^\s*home\s*=\s*(.+?)\s*$' | Select-Object -First 1
    if (-not $hit) { return $true }
    return (Test-Path -LiteralPath (Join-Path $hit.Matches[0].Groups[1].Value 'python.exe'))
}

# ---------------- Hub 設定（DataDir\settings.json） ----------------
$script:SettingsFile = Join-Path $script:DataDir 'settings.json'

# 外觀：瀏覽器的 localStorage 跟著網址（含 port）走，Hub 換 port 時會讀不到，所以這裡也存一份。
# 只收已知的欄位與簡單的名稱；沒有任何有效欄位時回 $null
function ConvertTo-HubLook($Value) {
    $look = [ordered]@{}
    foreach ($k in 'theme', 'accent', 'style', 'bg', 'side') {
        $v = $Value.$k
        if ($v -is [string] -and $v -cmatch '^[a-z]{1,20}$') { $look[$k] = $v }
    }
    if ($look.Count) { return [pscustomobject]$look }
    return $null
}

function Get-HubSettings {
    $o = [ordered]@{ pythonPath = ''; keepTools = $false; showKit = $false; appWindow = $true; notify = $true; look = $null }
    if (Test-Path -LiteralPath $script:SettingsFile) {
        try {
            $j = Read-JsonFile $script:SettingsFile
            if ($j.pythonPath) { $o.pythonPath = [string]$j.pythonPath }
            if ($j.keepTools -is [bool]) { $o.keepTools = $j.keepTools }
            if ($j.showKit -is [bool]) { $o.showKit = $j.showKit }
            if ($j.appWindow -is [bool]) { $o.appWindow = $j.appWindow }
            if ($j.notify -is [bool]) { $o.notify = $j.notify }
            $o.look = ConvertTo-HubLook $j.look
        } catch { }
    }
    return [pscustomobject]$o
}

# 開機自動啟動：不存在 settings.json，以「啟動」資料夾裡的捷徑為準，使用者自己刪掉捷徑也算關閉
function Get-AutoStartLink {
    $dir = [Environment]::GetFolderPath('Startup')
    if (-not $dir) { return $null }
    return (Join-Path $dir 'Dev-Toolbox Hub.lnk')
}

function Test-AutoStart {
    $link = Get-AutoStartLink
    if (-not $link -or -not [IO.File]::Exists($link)) { return $false }
    try {
        $target = (New-Object -ComObject WScript.Shell).CreateShortcut($link).TargetPath
        return ($target -ieq (Join-Path $InstallationRoot 'Run-Hub.bat'))   # 別份 Dev-Toolbox 的捷徑不算
    } catch { return $false }
}

function Set-AutoStart([bool]$On) {
    $link = Get-AutoStartLink
    if (-not $On) {
        if (Test-AutoStart) { [IO.File]::Delete($link) }
        return
    }
    $bat = Join-Path $InstallationRoot 'Run-Hub.bat'
    if (-not $link -or -not [IO.File]::Exists($bat)) { throw @{ code = 'AUTOSTART_FAILED'; message = '找不到「啟動」資料夾或 Run-Hub.bat，無法設定開機自動啟動。' } }
    try {
        $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
        $sc.TargetPath = $bat
        $sc.Arguments = 'web background'
        $sc.WorkingDirectory = $InstallationRoot
        $sc.WindowStyle = 7   # 最小化
        $sc.Description = '登入 Windows 後在背景啟動 Dev-Toolbox Hub'
        $sc.Save()
    } catch { throw @{ code = 'AUTOSTART_FAILED'; message = "無法設定開機自動啟動：$($_.Exception.Message)" } }
}

function Get-SettingsView {
    $o = Get-HubSettings
    $o | Add-Member -NotePropertyName autoStart -NotePropertyValue (Test-AutoStart)
    return $o
}

function Save-HubSettings($obj) {
    $json = ConvertTo-Json $obj -Depth 5
    $tmp = "$($script:SettingsFile).tmp"
    [System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $script:SettingsFile -Force
}

# 套用設定頁送來的項目。pythonPath 要先確認能用
function Update-HubSettings($b) {
    $cur = Get-HubSettings
    if ($null -ne $b.pythonPath) { $cur.pythonPath = ([string]$b.pythonPath).Trim().Trim('"') }
    if ($null -ne $b.keepTools) {
        if ($b.keepTools -isnot [bool]) { throw @{ code = 'BAD_ARGS'; message = 'keepTools 只能是 true 或 false' } }
        $cur.keepTools = $b.keepTools
    }
    if ($null -ne $b.showKit) {
        if ($b.showKit -isnot [bool]) { throw @{ code = 'BAD_ARGS'; message = 'showKit 只能是 true 或 false' } }
        $cur.showKit = $b.showKit
    }
    if ($null -ne $b.appWindow) {
        if ($b.appWindow -isnot [bool]) { throw @{ code = 'BAD_ARGS'; message = 'appWindow 只能是 true 或 false' } }
        $cur.appWindow = $b.appWindow
    }
    if ($null -ne $b.notify) {
        if ($b.notify -isnot [bool]) { throw @{ code = 'BAD_ARGS'; message = 'notify 只能是 true 或 false' } }
        $cur.notify = $b.notify
    }
    if ($null -ne $b.look) {
        $look = ConvertTo-HubLook $b.look
        if (-not $look) { throw @{ code = 'BAD_ARGS'; message = '外觀設定不正確' } }
        $cur.look = $look
    }
    if ($null -ne $b.autoStart) {
        if ($b.autoStart -isnot [bool]) { throw @{ code = 'BAD_ARGS'; message = 'autoStart 只能是 true 或 false' } }
        Set-AutoStart $b.autoStart
    }
    Save-HubSettings $cur
}

# 檢查 python 版本：啟動後不等它，由主迴圈的 Step-PythonChecks 收結果。回傳的檢查有 Result 才算完成：@{ ok; version; message }
# 結果快取 5 分鐘（以路徑＋檔案修改時間為鍵），設定頁不用每次都等 python 啟動；使用者按「檢查」或儲存路徑時用 -Fresh 重新檢查。
$script:PythonVersionCache = @{}   # 鍵 → 完成的檢查
$script:PythonChecks = @{}         # 鍵 → 進行中的檢查
function Start-PythonCheck([string]$Exe, [switch]$Fresh) {
    if (-not $Exe) { return @{ Result = @{ ok = $false; version = ''; message = '沒有路徑' } } }
    if (-not (Test-Path -LiteralPath $Exe -PathType Leaf)) { return @{ Result = @{ ok = $false; version = ''; message = '檔案不存在' } } }
    $key = $Exe.ToLowerInvariant() + '|' + ([IO.File]::GetLastWriteTimeUtc($Exe).Ticks)
    if ($script:PythonChecks.ContainsKey($key)) { return $script:PythonChecks[$key] }
    $hit = $script:PythonVersionCache[$key]
    if (-not $Fresh -and $hit -and $hit.At -gt (Get-Date).AddMinutes(-5)) { return $hit }
    $check = @{ Result = $null; At = Get-Date }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $Exe
        $psi.Arguments = '-c "import sys;print(\"%d.%d.%d\" % sys.version_info[:3])"'
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $check.Proc = [System.Diagnostics.Process]::Start($psi)
        [void]$check.Proc.StandardError.ReadToEndAsync()
        $check.Output = $check.Proc.StandardOutput.ReadToEndAsync()
        $check.Deadline = (Get-Date).AddSeconds(3)
        $script:PythonChecks[$key] = $check
    } catch { $check.Result = @{ ok = $false; version = ''; message = "無法執行：$($_.Exception.Message)" } }
    return $check
}

# 主迴圈每一輪呼叫一次
function Step-PythonChecks {
    foreach ($key in @($script:PythonChecks.Keys)) {
        $c = $script:PythonChecks[$key]
        $late = (Get-Date) -gt $c.Deadline
        if (-not $late -and -not ($c.Proc.HasExited -and $c.Output.IsCompleted)) { continue }
        $script:PythonChecks.Remove($key)
        $c.Result = Read-PythonCheck $c
        $c.At = Get-Date
        $c.Proc.Dispose()
        $script:PythonVersionCache[$key] = $c
    }
}

function Read-PythonCheck($Check) {
    try {
        if (-not $Check.Proc.HasExited) { try { $Check.Proc.Kill() } catch { }; return @{ ok = $false; version = ''; message = '執行逾時' } }
        $v = if ($Check.Output.IsCompleted) { ([string]$Check.Output.Result).Trim() } else { '' }
        if ($Check.Proc.ExitCode -ne 0 -or $v -notmatch '^(\d+)\.(\d+)\.(\d+)$') { return @{ ok = $false; version = ''; message = "無法執行（exit $($Check.Proc.ExitCode)）" } }
        $major = [int]$matches[1]; $minor = [int]$matches[2]
        if ($major -lt 3 -or ($major -eq 3 -and $minor -lt 11)) { return @{ ok = $false; version = $v; message = "版本 $v 太舊，需要 3.11 以上" } }
        return @{ ok = $true; version = $v; message = '' }
    } catch {
        return @{ ok = $false; version = ''; message = "無法執行：$($_.Exception.Message)" }
    }
}

function Get-PythonCandidates([string]$ToolDir) {
    # 依優先順序列出所有來源（含找不到的），給設定頁顯示與 Resolve-PythonExe 共用
    $list = @()
    if ($ToolDir) {
        $bundled = Join-Path $ToolDir 'runtime\python\python.exe'
        $list += [pscustomobject]@{ source = 'bundled'; label = '工具附帶的 Python'; path = $bundled; found = (Test-Path -LiteralPath $bundled -PathType Leaf) }
    }
    $sp = [string](Get-HubSettings).pythonPath
    $list += [pscustomobject]@{ source = 'settings'; label = 'Hub 設定指定的路徑'; path = $sp; found = [bool]($sp -and (Test-Path -LiteralPath $sp -PathType Leaf)) }
    $ev = [string]$env:DEVTOOLBOX_PYTHON
    $list += [pscustomobject]@{ source = 'env'; label = '環境變數 DEVTOOLBOX_PYTHON'; path = $ev; found = [bool]($ev -and (Test-Path -LiteralPath $ev -PathType Leaf)) }
    if ($ToolDir) {
        $vd = Join-Path $ToolDir '.venv'
        $list += [pscustomobject]@{ source = 'venv'; label = '工具的 .venv'; path = (Join-Path $vd 'Scripts\python.exe'); found = (Test-VenvUsable $vd) }
    }
    $py = Get-Command 'py' -ErrorAction SilentlyContinue
    $list += [pscustomobject]@{ source = 'py'; label = 'py 啟動器'; path = $(if ($py) { $py.Source } else { '' }); found = [bool]$py }
    $pp = ''
    foreach ($c in @(Get-Command 'python' -ErrorAction SilentlyContinue)) {
        if ($c.Source -notmatch 'WindowsApps') { $pp = $c.Source; break }
    }
    $list += [pscustomobject]@{ source = 'path'; label = 'PATH 上的 python'; path = $pp; found = [bool]$pp }
    return $list
}

function Resolve-PythonExe([string]$ToolDir) {
    $saved = Read-InstalledToolPython $ToolDir
    if ($saved) { return $saved }
    foreach ($c in @(Get-PythonCandidates $ToolDir)) {
        if ($c.found) { return $c.path }
    }
    return $null
}

# 輕量版可以使用的 python，依優先順序
function Get-ToolPythonPaths([string]$Store) {
    if ((Split-Path -Leaf $Store) -eq 'updates') { return @(Get-SharedPythonCandidates $Store) }
    return @(@(Get-PythonCandidates $null | Where-Object found | ForEach-Object path) + @(Get-SharedPythonCandidates))
}

# 從 Releases 挑出要安裝的套件。要執行 python 才知道能不能用輕量版（一個最多 3 秒），所以在背景做
function Start-ReleaseSelect($Tool, [string]$Repo, $Releases, [string]$Store) {
    return (Start-HubTask {
        param($dir, $manifests, $paths, $tool, $repo, $hubVersion, $releases)
        . (Join-Path $dir 'Tool-Updates.ps1')
        $script:ToolManifestCache = $manifests
        Select-ToolRelease $tool $repo $hubVersion $releases -LocalPython {
            param($id, $abi)
            foreach ($path in $paths) {
                $exe = Get-CompatibleToolPython $path $id '' $abi
                if ($exe) { return $exe }
            }
        }
    } @($PSScriptRoot, $script:ToolManifestCache.Clone(), @(Get-ToolPythonPaths $Store), $Tool, $Repo, [string]$script:HubManifest.version, @($Releases)))
}

function Invoke-ToolHttp([string]$Url, [string]$Method, [int]$TimeoutMs) {
    # 對工具打 HTTP（health／shutdown）。失敗回 $null，不擲例外。
    try {
        $req = [System.Net.HttpWebRequest]::Create($Url)
        $req.Method = $Method
        $req.Timeout = $TimeoutMs
        $req.ReadWriteTimeout = $TimeoutMs
        if ($Method -eq 'POST') {
            $req.ContentType = 'application/json'
            $req.Headers.Add('X-Toolbox-Request', '1')
            $body = [System.Text.Encoding]::UTF8.GetBytes('{}')
            $req.ContentLength = $body.Length
            $s = $req.GetRequestStream(); $s.Write($body, 0, $body.Length); $s.Close()
        }
        $resp = $req.GetResponse()
        $reader = New-Object System.IO.StreamReader($resp.GetResponseStream())
        $text = $reader.ReadToEnd()
        $resp.Close()
        return ($text | ConvertFrom-Json)
    } catch { return $null }
}

# Hub 啟動的工具還在不在；已經結束就從清單拿掉，不是使用者要它停的就記下來並通知
$script:ToolCrashes = @{}     # id → @{ At（epoch ms）; Code }，再次啟動時清掉
# id → @{ At（epoch ms）; Message; Log（有沒有這次啟動的記錄可看）}，再次啟動或裝好新版時清掉
$script:ToolStartErrors = @{}
function Add-ToolStartError([string]$Id, $Err, [bool]$HasLog) {
    $script:ToolStartErrors[$Id] = @{ At = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); Message = (Get-ErrorMessage $Err); Log = $HasLog }
}
function Test-ToolAlive([string]$Id) {
    $e = $script:ToolProcs[$Id]
    try { $e.Proc.Refresh(); if (-not $e.Proc.HasExited) { return $true } } catch { }
    $script:ToolProcs.Remove($Id)
    if ($e.Keep) { Save-KeptTools }
    # 代碼 0 是正常結束（例如在工具自己的視窗關閉）；讀不到代碼時不猜
    $code = $null
    try { $code = $e.Proc.ExitCode } catch { }
    if ($e.Stopping -or (Test-ToolSwitching $Id) -or $null -eq $code -or $code -eq 0) { return $false }
    $script:ToolCrashes[$Id] = @{ At = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); Code = $code }
    $jobs = @(Get-ActiveJobs $Id | ForEach-Object { $_.title })
    $text = "結束代碼 $code。點這裡打開 Hub 看記錄。"
    if ($jobs.Count) { $text = "當時正在進行：$($jobs -join '、')`n$text" }
    Add-HubEvent 'crash' 'fail' $Id "$(Get-ToolName $Id)：意外結束" $text
    return $false
}

# 工具最近一次啟動的輸出（jobs 資料夾裡的 .out／.err），只取最後 200 KB
function Get-ToolLog([string]$Id) {
    if ($Id -cnotmatch '^[a-z0-9]+(-[a-z0-9]+)*$') { throw @{ code = 'BAD_ARGS'; message = '工具 ID 不正確' } }
    $dir = Join-Path $script:DataDir 'jobs'
    $last = @(Get-ChildItem -LiteralPath $dir -Filter "$Id-*.out" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.BaseName -match ('^' + [regex]::Escape($Id) + '-\d{8}-\d{6}$') } | Sort-Object Name -Descending) | Select-Object -First 1
    if (-not $last) { return @{ ok = $true; startedAt = 0; output = ''; errors = '' } }
    $started = [datetime]::ParseExact($last.BaseName.Substring($Id.Length + 1), 'yyyyMMdd-HHmmss', [Globalization.CultureInfo]::InvariantCulture)
    return @{ ok = $true; startedAt = ([DateTimeOffset]$started).ToUnixTimeMilliseconds()
        output = Read-LogTail $last.FullName; errors = Read-LogTail ([IO.Path]::ChangeExtension($last.FullName, '.err')) }
}

function Read-LogTail([string]$Path) {
    $max = 200KB
    try {
        $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
        try {
            $cut = $fs.Length -gt $max
            if ($cut) { [void]$fs.Seek(-$max, [IO.SeekOrigin]::End) }
            $bytes = New-Object byte[] ([int]($fs.Length - $fs.Position))
            $n = $fs.Read($bytes, 0, $bytes.Length)
        } finally { $fs.Dispose() }
    } catch { return '' }
    # 從中間切開時略過第一個不完整的行。大多是 UTF-8；不是的話用系統編碼（Windows PowerShell 的輸出）
    $start = if ($cut) { [Array]::IndexOf($bytes, [byte]10) + 1 } else { 0 }
    try { $text = (New-Object Text.UTF8Encoding($false, $true)).GetString($bytes, $start, $n - $start) }
    catch { $text = [Text.Encoding]::Default.GetString($bytes, $start, $n - $start) }
    if ($cut) { $text = "（前面的內容已略過）`n$text" }
    return $text.TrimStart([char]0xFEFF)
}

# 對工具送出要求，不等回應。用 Step-ToolRequest 收結果；放著不收也沒關係
Add-Type -AssemblyName System.Net.Http
$script:ToolClient = & {
    $handler = New-Object System.Net.Http.HttpClientHandler
    $handler.UseProxy = $false
    $handler.AllowAutoRedirect = $false
    $client = New-Object System.Net.Http.HttpClient($handler)
    $client.DefaultRequestHeaders.ExpectContinue = $false
    $client
}
function Start-ToolRequest([string]$Url, [string]$Method, [int]$TimeoutMs, [switch]$HeadersOnly) {
    $req = New-Object System.Net.Http.HttpRequestMessage((New-Object System.Net.Http.HttpMethod($Method)), $Url)
    if ($Method -eq 'POST') {
        $req.Headers.Add('X-Toolbox-Request', '1')
        $req.Content = New-Object System.Net.Http.StringContent('{}', [Text.Encoding]::UTF8, 'application/json')
    }
    $cancel = New-Object System.Threading.CancellationTokenSource($TimeoutMs)
    $read = if ($HeadersOnly) { [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead } else { [System.Net.Http.HttpCompletionOption]::ResponseContentRead }
    return @{ Task = $script:ToolClient.SendAsync($req, $read, $cancel.Token); Cancel = $cancel; Deadline = (Get-Date).AddMilliseconds($TimeoutMs) }
}

# 還在等回傳 $null；完成回傳 @{ response }，連不上或逾時時 response 是 $null。回應用完要 Dispose
function Step-ToolRequest($Request) {
    if ($Request.Task.Status -eq 'RanToCompletion') { return @{ response = $Request.Task.Result } }
    if ($Request.Task.IsCompleted) { return @{ response = $null } }
    if ((Get-Date) -lt $Request.Deadline) { return $null }
    $Request.Cancel.Cancel()
    return @{ response = $null }
}

# 預設 port 有人在聽、但不是 Hub 啟動的工具：同時問它們是不是這個工具。沒有要問的時回傳空的 hashtable
function Start-ToolProbes($Tools) {
    $probes = @{}
    foreach ($t in $Tools) {
        if ($script:ToolProcs.ContainsKey($t.Id) -or -not $t.Installed -or -not $t.Manifest.web) { continue }
        $dp = [int]$t.Manifest.web.defaultPort
        if (Test-PortFree $dp) { continue }
        $probes[$t.Id] = Start-ToolRequest "http://127.0.0.1:$dp$($t.Manifest.web.health)" 'GET' 400
        $probes[$t.Id].Port = $dp
    }
    return $probes
}

# 還在等回傳 $null；全部問完回傳 工具 id → health。沒有回答的是 @{ unanswered = $true }：不能確定工具有沒有在執行
function Step-ToolProbes($Probes) {
    $done = @{}
    foreach ($id in $Probes.Keys) {
        $r = Step-ToolRequest $Probes[$id]
        if ($null -eq $r) { return $null }
        $done[$id] = $r.response
    }
    $health = @{}
    $silent = @()
    foreach ($id in $done.Keys) {
        if (-not $done[$id]) { $silent += $id; continue }
        try {
            if ([int]$done[$id].StatusCode -ge 500) { $silent += $id }
            else { $health[$id] = $done[$id].Content.ReadAsStringAsync().Result | ConvertFrom-Json }
        } catch { } finally { $done[$id].Dispose() }
    }
    if ($silent.Count) { $script:ListenCache.At = [datetime]::MinValue }   # 可能剛剛關閉，監聽表還是舊的
    foreach ($id in $silent) { if (-not (Test-PortFree $Probes[$id].Port)) { $health[$id] = @{ unanswered = $true } } }
    return $health
}

# $Strict：會刪除檔案或換版本的操作用。port 上的程式沒有回應時擲例外，不當成沒有在執行
function Get-ToolStatus($t, $Health, [switch]$Strict) {
    # 執行中資訊：優先看 Hub 自己spawn 的行程，再看預設 port 上是否有現成服務。
    # $Health：Step-ToolProbes 問到的結果；沒有給就當場問（最多 0.4 秒，只有使用者操作或安裝步驟才這樣用）
    if ($script:ToolProcs.ContainsKey($t.Id)) {
        $e = $script:ToolProcs[$t.Id]
        if (-not (Test-ToolAlive $t.Id)) { return $null }
        return [pscustomobject]@{ port = $e.Port; url = $e.Url; pid = [int]$e.Proc.Id; managed = $true; keep = [bool]($e.Keep -and (Get-HubSettings).keepTools) }
    }
    if ($t.Installed -and $t.Manifest.web) {
        $dp = [int]$t.Manifest.web.defaultPort
        if ($Strict) { $script:ListenCache.At = [datetime]::MinValue }   # 半秒前還沒有人在聽，不代表現在沒有
        if (-not (Test-PortFree $dp)) {
            $h = if ($Health) { $Health[$t.Id] }
                elseif ($Strict) { Read-ToolHealth $t $dp }
                else { Invoke-ToolHttp "http://127.0.0.1:$dp$($t.Manifest.web.health)" 'GET' 400 }
            if ($h -and $h.ok -and [string]$h.id -eq $t.Id) {
                return [pscustomobject]@{ port = $dp; url = "http://127.0.0.1:$dp"; pid = [int]$h.pid; managed = $false }
            }
        }
    }
    return $null
}

# 問 port 上的程式是不是這個工具（最多 0.4 秒）。有回答但不是健康檢查的內容，就是別的程式，回傳 $null；沒有回答就擲例外
function Read-ToolHealth($t, [int]$ToolPort) {
    $request = Start-ToolRequest "http://127.0.0.1:$ToolPort$($t.Manifest.web.health)" 'GET' 400
    while ($null -eq ($answer = Step-ToolRequest $request)) { Start-Sleep -Milliseconds 10 }
    $response = $answer.response
    if ($response) {
        try {
            if ([int]$response.StatusCode -lt 500) {
                try { return ($response.Content.ReadAsStringAsync().Result | ConvertFrom-Json) } catch { return $null }
            }
        } finally { $response.Dispose() }
    }
    $script:ListenCache.At = [datetime]::MinValue   # 可能剛剛關閉，監聽表還是舊的
    if (Test-PortFree $ToolPort) { return $null }
    throw @{ code = 'TOOL_UNKNOWN'; message = "port $ToolPort 上的程式沒有回應，無法確認 $($t.Name) 是不是還在執行。請先關閉它，或稍後再試。" }
}

# 啟動分兩段：Start-ToolBegin 只負責開行程（立即回傳），Step-ToolStart 每次檢查一下 READY 行。
# HTTP 端點用延後回應（Add-PendingResponse）輪詢 Step-ToolStart，啟動中 Hub 仍能處理其他請求；
# 更新流程等同步呼叫端用 Start-ToolService（內部自己輪詢到完成）。
function Start-ToolService([string]$Id) {
    $st = Start-ToolBegin $Id
    if ($st.Done) { return $st.Result }
    while ($true) {
        $r = Step-ToolStart $st
        if ($null -ne $r) { return $r }
        Start-Sleep -Milliseconds 300
    }
}

function Start-ToolBegin([string]$Id) {
    $t = @(Get-Tools | Where-Object { $_.Id -eq $Id }) | Select-Object -First 1
    if (-not $t) { throw @{ code = 'TOOL_NOT_FOUND'; message = "找不到工具：$Id" } }
    if (-not $t.Installed) { throw @{ code = 'ENV_MISSING'; message = "$Id：$($t.Error)" } }
    if ($t.Source -eq 'link') { Open-ToolLink $t.Url; return @{ Done = $true; Result = @{ opened = $true } } }
    if (-not $t.Manifest.web -and $t.Manifest.cli) {
        if ($t.Id -cnotmatch '^[a-z0-9]+(-[a-z0-9]+)*$') { throw '工具 ID 不符合工具規格。' }
        $cli = Join-Path $PSScriptRoot 'hub.ps1'
        $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', ('"{0}"' -f $cli),
            '-InstallationRoot', ('"{0}"' -f $InstallationRoot), 'run', $t.Id)
        Start-Process -FilePath 'powershell.exe' -ArgumentList $args -WorkingDirectory $t.Dir
        return @{ Done = $true; Result = @{ opened = $true } }
    }
    if ($script:ToolStarting.ContainsKey($Id)) { throw @{ code = 'ALREADY_STARTING'; message = "$Id 正在啟動中" } }
    if ($script:ToolProcs.ContainsKey($Id)) { throw @{ code = 'ALREADY_RUNNING'; message = "$Id 已在執行（port $($script:ToolProcs[$Id].Port)）" } }
    $st = Get-ToolStatus $t
    if ($st) { throw @{ code = 'ALREADY_RUNNING'; message = "$Id 已在 127.0.0.1:$($st.port) 運行（非 Hub 啟動）" } }
    if (-not $t.Manifest.web) { throw @{ code = 'BAD_ARGS'; message = "$Id 沒有 Web 模式，請用 CLI：hub run $Id" } }

    $entryRel = [string]$t.Manifest.web.entry
    $entry = Join-Path $t.Dir $entryRel
    if (-not (Test-Path -LiteralPath $entry)) { throw @{ code = 'ENV_MISSING'; message = "找不到 Web 入口：$entryRel" } }

    # port 由工具自己找（預設 port 往上 +20，再不行請系統配），實際 port 從 READY 行讀回來。
    # 不能由 Hub 先探測再指定：被 Windows 保留的 port 沒有人在聽，探測會誤判成「空的」。
    $hubOrigin = "http://127.0.0.1:$Port"
    # 不帶 -ParentPid 的工具不會跟著 Hub 結束
    $keep = [bool](Get-HubSettings).keepTools

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $outFile = Join-Path $script:DataDir "jobs\$Id-$stamp.out"
    $errFile = Join-Path $script:DataDir "jobs\$Id-$stamp.err"

    $kind = [string]$t.Manifest.runtime.kind
    switch ($kind) {
        'powershell' {
            $exe = 'powershell.exe'
            $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $entry), '-HubOrigin', $hubOrigin)
            if (-not $keep) { $argList += @('-ParentPid', $PID) }
        }
        'python' {
            $exe = Resolve-PythonExe $t.Dir
            if (-not $exe) { throw @{ code = 'ENV_MISSING'; message = '找不到 Python（建議在工具資料夾建立 .venv）' } }
            # Start-Process joins ArgumentList into one command line.
            $argList = @(('"{0}"' -f $entry), '--hub-origin', $hubOrigin)
            if (-not $keep) { $argList += @('--parent-pid', $PID) }
            # py 啟動器要顯式加 -3：無 BOM 腳本的 shebang「#!/usr/bin/env python3」會讓
            # py.exe 改沿 PATH 找 python3，撞到 Microsoft Store 佔位別名（exit 9009）。
            if ((Split-Path -Leaf $exe) -imatch '^py\d*\.exe$') { $argList = @('-3') + $argList }
        }
        'exe' {
            $exe = $entry
            $argList = @('--hub-origin', $hubOrigin)
            if (-not $keep) { $argList += @('--parent-pid', $PID) }
        }
        default { throw @{ code = 'ENV_MISSING'; message = "不支援的 runtime：$kind" } }
    }

    $savedPython = Read-InstalledToolPython $t.Dir
    $dependencies = Join-Path $t.Dir 'runtime-deps'
    if (-not [IO.Directory]::Exists($dependencies)) { $dependencies = '' }
    $st = @{ Done = $false; Id = $Id; Check = $null; Proc = $null; Exe = $exe; Arguments = $argList; Dir = $t.Dir; Python = $savedPython; Dependencies = $dependencies
        OutFile = $outFile; ErrFile = $errFile; Deadline = $null; Keep = $keep; Origin = $hubOrigin }
    if ($savedPython) {
        # 輕量版：先確認它用的 Python 還能用。要執行 python（最多 3 秒），所以在背景做，由 Step-ToolStart 接著啟動
        $st.Check = Start-HubTask {
            param($dir, $exe, $id, $dependencies)
            . (Join-Path $dir 'Tool-Updates.ps1')
            [bool](Get-CompatibleToolPython $exe $id $dependencies)
        } @($PSScriptRoot, $savedPython, $Id, $dependencies)
    } else { Start-ToolProcess $st }
    $script:ToolStarting[$Id] = $true
    return $st
}

function Start-ToolProcess($St) {
    $previousPython = $env:DEVTOOLBOX_PYTHON
    $previousPythonPath = $env:PYTHONPATH
    try {
        if ($St.Python) { $env:DEVTOOLBOX_PYTHON = $St.Python }
        if ($St.Dependencies) { $env:PYTHONPATH = $St.Dependencies }
        $St.Proc = Start-Process -FilePath $St.Exe -ArgumentList $St.Arguments -WorkingDirectory $St.Dir `
            -WindowStyle Hidden -PassThru `
            -RedirectStandardOutput $St.OutFile -RedirectStandardError $St.ErrFile
    } finally { $env:DEVTOOLBOX_PYTHON = $previousPython; $env:PYTHONPATH = $previousPythonPath }
    if (-not $St.Proc) { throw @{ code = 'START_FAILED'; message = "無法啟動 $($St.Id)" } }
    $null = $St.Proc.Handle   # 先取得 handle，結束後才讀得到 ExitCode
    $script:ToolCrashes.Remove($St.Id)
    $script:ToolStartErrors.Remove($St.Id)
    # 等 READY 行（寫入 logfile）；工具啟動通常 <5 秒，給 30 秒上限
    $St.Deadline = (Get-Date).AddSeconds(30)
}

# 檢查一次啟動狀態：完成回傳結果物件、失敗 throw、還在等回傳 $null
function Step-ToolStart($St) {
    $Id = $St.Id; $outFile = $St.OutFile; $errFile = $St.ErrFile
    try {
        if ($St.Check) {
            $r = Step-HubTask $St.Check
            if ($null -eq $r) { return $null }
            $St.Check = $null
            if (-not $r.Data[-1]) { throw @{ code = 'ENV_MISSING'; message = '此工具的輕量版需要相容的本機 Python。請檢查 Python 環境。' } }
            Start-ToolProcess $St
            return $null
        }
        $toolProc = $St.Proc
        if (Test-Path -LiteralPath $outFile) {
            # 子行程的 stdout 檔句柄帶 Write 存取，必須用 FileShare.ReadWrite 開，否則 ReadAllText 必然 SharingViolation
            $txt = ''
            try {
                $fs = New-Object System.IO.FileStream($outFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
                $txt = $sr.ReadToEnd()
                $sr.Dispose(); $fs.Dispose()
            } catch { $txt = '' }
            if ($txt -match 'READY http://127\.0\.0\.1:(\d+)') {
                $readyPort = [int]$matches[1]
                $url = "http://127.0.0.1:$readyPort"
                $script:ToolProcs[$Id] = @{ Proc = $toolProc; Port = $readyPort; Url = $url; OutFile = $outFile; ErrFile = $errFile; StartedAt = (Get-Date); Keep = $St.Keep; Origin = $St.Origin }
                if ($St.Keep) { Save-KeptTools }
                $script:ToolStarting.Remove($Id)
                return [pscustomobject]@{ port = $readyPort; url = $url; pid = [int]$toolProc.Id; managed = $true }
            }
        }
        $toolProc.Refresh()
        if ($toolProc.HasExited) {
            # 只帶最後幾行；總覽每 3 秒會讀一次，太長的行要截斷。完整輸出在啟動記錄
            $err = ' ' + (((Read-LogTail $errFile).TrimEnd() -split "`r?`n" | Select-Object -Last 5 | ForEach-Object { Cut-Text $_ 200 }) -join ' / ')
            throw @{ code = 'START_FAILED'; message = "$Id 啟動即結束（exit $($toolProc.ExitCode)）$err" }
        }
        if ((Get-Date) -gt $St.Deadline) {
            try { & taskkill.exe /T /F /PID $toolProc.Id 2>&1 | Out-Null } catch {}
            throw @{ code = 'START_TIMEOUT'; message = "$Id 30 秒內沒有出現 READY 行" }
        }
        return $null
    } catch {
        $script:ToolStarting.Remove($Id)
        Add-ToolStartError $Id $_ ([bool]$St.Proc)
        throw
    }
}

function Stop-ToolService([string]$Id) {
    $st = Stop-ToolBegin $Id
    while ($true) {
        $r = Step-ToolStop $st
        if ($null -ne $r) { return $r }
        Start-Sleep -Milliseconds 300
    }
}

function Stop-ToolBegin([string]$Id) {
    if (-not $script:ToolProcs.ContainsKey($Id)) { return (Stop-ExternalToolBegin $Id) }
    $e = $script:ToolProcs[$Id]
    $e.Stopping = $true   # 使用者要它停的，不算意外結束
    # 優先請服務自己乾淨關機（TOOL-SPEC POST /api/shutdown），5 秒後還在就殺整棵樹
    [void](Start-ToolRequest "$($e.Url)/api/shutdown" 'POST' 5000)
    return @{ Id = $Id; Entry = $e; Deadline = (Get-Date).AddSeconds(5) }
}

# 外部啟動（不是 Hub 開的）工具：先請它自己關閉（POST /api/shutdown）；5 秒後還在聽 port，
# 才結束「正在聽這個 port、而且確定是這個工具」的行程：
#   - 聽 port 的 PID 要等於工具 /api/health 自己回報的 pid
#   - 那個行程的命令列要含這個工具的資料夾路徑或資料夾名稱
# 任一項比對不上就拒絕，不會誤殺其他程式。
function Stop-ExternalToolBegin([string]$Id) {
    $t = @(Get-Tools | Where-Object { $_.Id -ceq $Id }) | Select-Object -First 1
    if (-not $t) { throw @{ code = 'TOOL_NOT_FOUND'; message = "找不到工具：$Id" } }
    $st = Get-ToolStatus $t
    if (-not $st) { throw @{ code = 'NOT_RUNNING'; message = "$($t.Name) 沒有在執行" } }
    [void](Start-ToolRequest "$($st.url)/api/shutdown" 'POST' 5000)
    return @{ Id = $Id; External = $true; Tool = $t; Port = [int]$st.port; HealthPid = [int]$st.pid; Deadline = (Get-Date).AddSeconds(5) }
}

function Step-ExternalToolStop($St) {
    $script:ListenCache.At = [datetime]::MinValue   # 每次都重查監聽表
    if (Test-PortFree $St.Port) { return [pscustomobject]@{ stopped = $true; clean = $true; external = $true } }
    if ((Get-Date) -lt $St.Deadline) { return $null }
    # 自己沒有關：找出聽這個 port 的行程並確認身分
    $owner = @(Get-NetTCPConnection -LocalPort $St.Port -State Listen -ErrorAction SilentlyContinue |
        Where-Object { $_.LocalAddress -in '127.0.0.1', '0.0.0.0', '::1', '::' } | Select-Object -ExpandProperty OwningProcess -Unique)
    if ($owner.Count -ne 1 -or $owner[0] -le 4) {
        throw @{ code = 'STOP_REFUSED'; message = "$($St.Tool.Name) 沒有回應關閉要求，而且找不到唯一一個在聽 port $($St.Port) 的行程，Hub 不會強制結束。請到它自己的視窗關閉。" }
    }
    $procId = [int]$owner[0]
    if ($St.HealthPid -gt 0 -and $procId -ne $St.HealthPid) {
        throw @{ code = 'STOP_REFUSED'; message = "在聽 port $($St.Port) 的行程（pid $procId）和工具回報的 pid（$($St.HealthPid)）不一致，Hub 不會強制結束。請到它自己的視窗關閉。" }
    }
    $cmd = [string](Get-CimInstance Win32_Process -Filter "ProcessId=$procId" -ErrorAction SilentlyContinue).CommandLine
    $dir = [string]$St.Tool.Dir
    $leaf = if ($dir) { Split-Path -Leaf $dir } else { '' }
    $match = ($dir -and $cmd.IndexOf($dir, [StringComparison]::OrdinalIgnoreCase) -ge 0) -or
        ($leaf -and $cmd.IndexOf($leaf, [StringComparison]::OrdinalIgnoreCase) -ge 0)
    if (-not $match) {
        throw @{ code = 'STOP_REFUSED'; message = "在聽 port $($St.Port) 的行程（pid $procId）看起來不是 $($St.Tool.Name)（命令列裡找不到工具資料夾），Hub 不會強制結束。請到它自己的視窗關閉。" }
    }
    & taskkill.exe /T /F /PID $procId 2>&1 | Out-Null
    return [pscustomobject]@{ stopped = $true; clean = $false; external = $true; pid = $procId }
}

# 檢查一次停止狀態：完成回傳結果、還在等回傳 $null
function Step-ToolStop($St) {
    if ($St.External) { return (Step-ExternalToolStop $St) }
    $e = $St.Entry
    $gone = $false
    try { $e.Proc.Refresh(); $gone = $e.Proc.HasExited } catch { $gone = $true }
    if (-not $gone -and (Get-Date) -lt $St.Deadline) { return $null }
    if (-not $gone) { & taskkill.exe /T /F /PID $e.Proc.Id 2>&1 | Out-Null }
    $script:ToolProcs.Remove($St.Id)
    if ($e.Keep) { Save-KeptTools }
    return [pscustomobject]@{ stopped = $true; clean = $gone }
}

# ---------------- 進行中的工作與通知 ----------------
# 查詢在背景（Tool-Jobs.ps1），主迴圈只更新要查的工具、收下結果。
# 要通知的事寫進 DataDir\hub-events.json，由通知區圖示（Hub-Tray.ps1）顯示；頁面關著或在背景時也收得到。
$script:JobWatch = $null
$script:JobsOverdue = 0            # 最後一次等到逾時的重查編號
$script:ExternalToolUrls = @{}     # 在 Hub 外啟動的工具，由 Get-ToolsView 更新
$script:EventsFile = Join-Path $script:DataDir 'hub-events.json'
$script:EventItems = @()
$script:NextWatchStep = [datetime]::MinValue
$script:FocusTool = $null
$script:NotifyMinSeconds = 10      # 成功的工作至少跑這麼久才通知，很快做完的不打擾

function Start-JobWatch {
    $watch = [hashtable]::Synchronized(@{ targets = @{}; runs = @{}; jobs = [hashtable]::Synchronized(@{}); state = [hashtable]::Synchronized(@{}); ask = 0; done = 0; ended = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)); stop = $false })
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({ param($dir, $w) . (Join-Path $dir 'Tool-Jobs.ps1'); Invoke-JobWatch $w }).AddArgument($PSScriptRoot).AddArgument($watch)
    $script:JobWatch = @{ PS = $ps; Data = $watch; Async = $ps.BeginInvoke() }
}

function Get-ActiveJobs([string]$Id) {
    if (-not $script:JobWatch) { return }
    foreach ($j in @($script:JobWatch.Data.jobs[$Id])) { if ($j) { $j } }
}

# 工作狀態可不可信：ok、retry（剛開始查不到，不到 10 秒）、stale（查不到超過 10 秒，資料是舊的）、
# unknown（一直查不到）；還沒查過第一次時是空字串
function Get-JobsInfo([string]$Id) {
    $s = if ($script:JobWatch) { $script:JobWatch.Data.state[$Id] }
    if (-not $s) { return [pscustomobject]@{ status = ''; at = 0L } }
    # 要求重查卻等到逾時：在那之後還沒查到的都算舊資料，不能當成沒有工作
    $status = if ($s.ok -and [int]$s.round -lt $script:JobsOverdue) { 'stale' } elseif ($s.ok) { 'ok' } elseif ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - $(if ($s.at) { $s.at } else { $s.since }) -lt 10000) { 'retry' } elseif ($s.at) { 'stale' } else { 'unknown' }
    return [pscustomobject]@{ status = $status; at = [long]$s.at }
}

# 要求背景立刻重查一輪；Test-JobsFresh 回傳查完了沒（工具都沒回應時最多等 10 秒，之後沒查到的工具在 Get-JobsInfo 算過期）
function Request-JobsFresh {
    $script:NextWatchStep = [datetime]::MinValue
    Step-ToolWatch   # 先更新要查的工具清單
    $script:JobWatch.Data.ask++
    return @{ Number = $script:JobWatch.Data.ask; Deadline = (Get-Date).AddSeconds(10) }
}
function Test-JobsFresh($Ask) {
    if ($script:JobWatch.Data.done -ge $Ask.Number) { return $true }
    if ((Get-Date) -le $Ask.Deadline) { return $false }
    $script:JobsOverdue = [Math]::Max($script:JobsOverdue, [int]$Ask.Number)
    return $true
}

function Add-HubEvent([string]$Kind, [string]$Status, [string]$ToolId, [string]$Title, [string]$Text) {
    $last = if ($script:EventItems.Count) { [long]$script:EventItems[-1].seq } else { 0L }
    $seq = [Math]::Max([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(), $last + 1)   # 用時間當序號，Hub 重開後仍會遞增
    $script:EventItems = @(@($script:EventItems) + [pscustomobject]@{ seq = $seq; kind = $Kind; status = $Status; tool = $ToolId; title = $Title; text = $Text } | Select-Object -Last 20)
    try {
        $tmp = "$($script:EventsFile).tmp"
        [IO.File]::WriteAllText($tmp, (ConvertTo-Json @{ items = $script:EventItems } -Depth 4), (New-Object Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $script:EventsFile -Force
    } catch { }
}

function Get-ToolName([string]$Id) {
    $t = @(Get-Tools | Where-Object Id -CEQ $Id) | Select-Object -First 1
    if ($t) { return [string]$t.Name }
    return $Id
}

function Format-Elapsed([long]$StartedAt) {
    if ($StartedAt -le 0) { return '' }
    $sec = [int](([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - $StartedAt) / 1000)
    if ($sec -ge 3600) { return "耗時 $([Math]::Floor($sec / 3600)) 小時 $([Math]::Floor(($sec % 3600) / 60)) 分" }
    if ($sec -ge 60) { return "耗時 $([Math]::Floor($sec / 60)) 分 $($sec % 60) 秒" }
    return "耗時 $sec 秒"
}

# 主迴圈每秒做一次
function Step-ToolWatch {
    if ((Get-Date) -lt $script:NextWatchStep) { return }
    $script:NextWatchStep = (Get-Date).AddSeconds(1)
    foreach ($id in @($script:ToolProcs.Keys)) { [void](Test-ToolAlive $id) }   # 頁面關著時也要發現工具結束
    $w = $script:JobWatch.Data
    $targets = @{}; $runs = @{}
    foreach ($id in $script:JobToolIds) {
        if ($script:ToolProcs.ContainsKey($id)) { $runs[$id] = [string]$script:ToolProcs[$id].Proc.Id; $targets[$id] = [string]$script:ToolProcs[$id].Url }
        elseif ($script:ExternalToolUrls.ContainsKey($id)) { $targets[$id] = [string]$script:ExternalToolUrls[$id] }
    }
    $w.runs = $runs
    $w.targets = $targets
    while ($w.ended.Count) {
        $e = $w.ended[0]; $w.ended.RemoveAt(0)
        $job = $e.job
        if ($job.status -eq 'stopped' -or -not (Get-HubSettings).notify) { continue }   # 使用者自己停的不用通知
        $seconds = if ($job.startedAt) { ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - $job.startedAt) / 1000 } else { 0 }
        if ($job.status -eq 'ok' -and $seconds -lt $script:NotifyMinSeconds) { continue }
        $title = "$(Get-ToolName $e.tool)：$(if ($job.status -eq 'ok') { '完成' } else { '失敗' })"
        Add-HubEvent 'job' $job.status $e.tool $title ((@($job.title, (Cut-Text $job.detail 120), (Format-Elapsed $job.startedAt)) | Where-Object { $_ }) -join "`n")
    }
}

# ---------------- 卡片副標與工作歷史（總覽頁用） ----------------
$script:RuntimeDetailCache = @{}

function Get-RuntimeDetail($t) {
    # 未啟動卡片的副標：「Python 3.12.7（自動偵測）」／「Windows PowerShell 5.1」。
    # /api/tools 每幾秒會被輪詢，候選掃描與直譯器版本都進快取
    # （venv 事後新增／移除要重啟 Hub 才更新，可接受）。
    $kind = [string]$t.Manifest.runtime.kind
    if ($kind -eq 'powershell') { return "Windows PowerShell $($PSVersionTable.PSVersion.Major).$($PSVersionTable.PSVersion.Minor)" }
    if ($kind -ne 'python') { return $kind }
    $key = "cand|$($t.Dir)|$((Get-HubSettings).pythonPath)"
    if (-not $script:RuntimeDetailCache.ContainsKey($key)) {
        $script:RuntimeDetailCache[$key] = @(Get-PythonCandidates $t.Dir | Where-Object { $_.found }) | Select-Object -First 1
    }
    $first = $script:RuntimeDetailCache[$key]
    if (-not $first) { return 'Python（未找到直譯器）' }
    $vkey = "ver|$($first.source)|$($first.path)"
    if (-not $script:RuntimeDetailCache.ContainsKey($vkey)) {
        $v = (Start-PythonCheck $first.path).Result   # 還沒查到時先不顯示版本，下次輪詢再補
        if ($v) { $script:RuntimeDetailCache[$vkey] = if ($v.ok) { $v.version } else { '' } }
    }
    $ver = [string]$script:RuntimeDetailCache[$vkey]
    $tag = switch ($first.source) {
        'settings' { 'Hub 設定' }
        'venv'     { '工具 .venv' }
        'bundled'  { '工具附帶' }
        'env'      { '環境變數' }
        default    { '自動偵測' }
    }
    if ($ver) { return "Python $ver（$tag）" }
    return "Python（$tag）"
}

function Read-JsonlTail([string]$Path, [int]$Count, [scriptblock]$TimeOf, [long]$Since, [switch]$Head) {
    # 讀 jsonl 的最新 N 筆，加上 $Since（epoch ms）之後的全部，今天的統計才不會少算（預設檔尾＝最新；OCM 的歷史檔最新在前，用 -Head）。
    # $TimeOf：回傳一筆的時間（epoch ms），-1＝不列入。
    # 用 FileShare.ReadWrite 開啟，工具正在附掛寫入時也能讀；單行解析壞了略過。
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return @() }
    $lines = $null
    try {
        $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $bytes = New-Object byte[] $fs.Length
            if ($bytes.Length -gt 0) { [void]$fs.Read($bytes, 0, $bytes.Length) }
        } finally { $fs.Dispose() }
        $lines = [System.Text.Encoding]::UTF8.GetString($bytes) -split "`n"
        if ($lines.Count -gt 0) { $lines[0] = $lines[0].TrimStart([char]0xFEFF) }   # 防 BOM 殘留
    } catch { return @() }
    $out = New-Object Collections.ArrayList
    if ($Head) { $idx = 0; $dir = 1; $stop = $lines.Count }
    else { $idx = $lines.Count - 1; $dir = -1; $stop = -1 }
    while ($idx -ne $stop) {
        $ln = (([string]$lines[$idx]) -replace "`r", '').Trim()
        $idx += $dir
        if (-not $ln) { continue }
        try { $rec = $ln | ConvertFrom-Json } catch { continue }
        $time = & $TimeOf $rec
        if ($time -lt 0) { continue }
        if ($out.Count -ge $Count -and $time -lt $Since) { break }
        [void]$out.Add($rec)
    }
    return $out
}

function ConvertTo-TimeMs([string]$s) {
    # ISO8601（含／不含 offset）或 'yyyy-MM-dd HH:mm:ss' → epoch ms；失敗回 0
    if (-not $s) { return 0 }
    try { return ([System.DateTimeOffset]::Parse($s, [System.Globalization.CultureInfo]::InvariantCulture)).ToUnixTimeMilliseconds() } catch { return 0 }
}

function Cut-Text([string]$s, [int]$Max) {
    $s = [string]$s
    if ($s.Length -le $Max) { return $s }
    return $s.Substring(0, $Max - 1) + [char]0x2026
}

$script:ActivityCache = $null
function Get-Activity([int]$Limit) {
    # 聚合各工具真實工作歷史：直接讀 dataDir 的 history.jsonl（工具沒啟動也查得到）。
    # 只列有操作記錄概念的工具：Build Runner（建置）、Git Ref Manager（同步等 job）、
    # Agents Cfg Manager（打包／解開／複製）。歸一化成 {tool,title,detail,time,status}。
    $items = @()
    if (-not $env:DEVTOOLBOX_DATA -and -not $env:LOCALAPPDATA) { return [pscustomobject]@{ ok = $true; result = @() } }
    $base = Get-ToolDataRoot
    $today = ([DateTimeOffset](Get-Date).Date).ToUnixTimeMilliseconds()
    # 總覽每幾秒會查一次：檔案沒變就用上次的結果
    $stamp = "$today|$Limit" + -join @(foreach ($id in 'build-runner', 'git-ref-manager', 'agents-cfg-manager') {
        $fi = New-Object IO.FileInfo (Join-Path $base "$id\history.jsonl")
        if ($fi.Exists) { "|$($fi.Length),$($fi.LastWriteTimeUtc.Ticks)" } else { '|' }
    })
    if ($script:ActivityCache -and $script:ActivityCache.Stamp -ceq $stamp) { return $script:ActivityCache.View }

    # Build Runner：state success/failed/stopped，時間為 UTC ISO
    foreach ($h in @(Read-JsonlTail (Join-Path $base 'build-runner\history.jsonl') 30 { param($r) ConvertTo-TimeMs ([string]$r.endedAt) } $today)) {
        $st = switch ($h.state) { 'success' { 'ok' } 'stopped' { 'stopped' } 'failed' { 'fail' } default { 'warn' } }
        $title = Cut-Text (@(@($h.workspace, $h.recipe) | Where-Object { $_ }) -join ' · ') 90
        if (-not $title) { $title = '建置' }
        $det = @()
        if ($h.state -ne 'success') {
            if ($h.rootError -and $h.rootError.text) { $det += Cut-Text ([string]$h.rootError.text) 120 }
            elseif ($h.message) { $det += Cut-Text ([string]$h.message) 120 }
        }
        if ($null -ne $h.durationSec) {
            $m = [Math]::Round([double]$h.durationSec / 60)
            $det += $(if ($m -ge 1) { "耗時 $m 分" } else { "耗時 $([Math]::Round([double]$h.durationSec)) 秒" })
        }
        $items += [pscustomobject]@{ tool = 'build-runner'; title = $title; detail = ($det -join '，')
            time = (ConvertTo-TimeMs ([string]$h.endedAt)); status = $st }
    }

    # Git Ref Manager：job 歷史，state Done/Failed/Cancelled（Running 不會落盤），時間為本地 'yyyy-MM-dd HH:mm:ss'
    foreach ($h in @(Read-JsonlTail (Join-Path $base 'git-ref-manager\history.jsonl') 30 {
        param($r) if ($r.kind -eq 'sync-preview') { -1 } else { ConvertTo-TimeMs ([string]$r.endedAt) }   # 預覽不是實際工作，不進時間軸
    } $today)) {
        $kindCn = switch ($h.kind) {
            'sync-apply'    { '本地同步' }
            'sync-preview'  { '同步預覽' }
            'fetch'         { '抓取遠端' }
            'worktree'      { '建工作樹' }
            default         { [string]$h.kind }
        }
        $title = $kindCn
        if ($h.meta) {
            $srcName = if ($h.meta.src) { Split-Path ([string]$h.meta.src) -Leaf } else { '' }
            # 抓取遠端和建工作樹沒有 dsts：空值要先濾掉，Split-Path 收到空字串會擲例外
            $nDst = @($h.meta.dsts | Where-Object { $_ } | ForEach-Object { Split-Path ([string]$_) -Leaf } | Where-Object { $_ })
            if ($srcName -and $nDst.Count -ge 1) {
                $t1 = $nDst[0]
                $more = if ($nDst.Count -gt 1) { " 等 $($nDst.Count) 個" } else { '' }
                $title = "$kindCn：$srcName → $t1$more"
            } elseif ($h.meta.branch) {
                $title = "$kindCn：$([string]$h.meta.branch)"
            }
        }
        $r = $h.result
        $det = @()
        if ($r.applied) { $det += "更新 $($r.applied) 個 ref" }
        if ($r.created) { $det += "建立 $($r.created) 個" }
        $sk = 0
        if ($null -ne $r.conflictSkipped) { $sk += [int]$r.conflictSkipped }
        # 落盤欄位是 skippedSubmodules 陣列（skippedCount 只是 GRM API 的顯示值）
        if ($null -ne $r.skippedSubmodules) { $sk += @($r.skippedSubmodules).Count }
        if ($sk -gt 0) { $det += "略過 $sk 個" }
        # 注意：@($null).Count 是 1，必須先判 $null（sync-preview/worktree 沒有 failed 欄位）
        $nFail = if ($null -ne $r.failed) { @($r.failed).Count } else { 0 }
        if ($nFail -gt 0) { $det += "失敗 $nFail 個" }
        if ($h.error) { $det += Cut-Text ([string]$h.error) 100 }
        $st = 'ok'
        if ($h.state -eq 'Failed' -or $nFail -gt 0) { $st = 'fail' } elseif ($h.state -eq 'Cancelled') { $st = 'stopped' } elseif ($sk -gt 0) { $st = 'warn' }
        $items += [pscustomobject]@{ tool = 'git-ref-manager'; title = (Cut-Text $title 90); detail = ($det -join '，')
            time = (ConvertTo-TimeMs ([string]$h.endedAt)); status = $st }
    }

    # Agents Cfg Manager：欄位自帶 status，檔案最新在前 → 讀檔頭
    foreach ($h in @(Read-JsonlTail (Join-Path $base 'agents-cfg-manager\history.jsonl') 30 { param($r) ConvertTo-TimeMs ([string]$r.time) } $today -Head)) {
        $actCn = switch ($h.action) {
            'pack'   { '打包設定檔' }
            'unpack' { '解開設定檔' }
            'copy'   { '複製設定' }
            default  { [string]$h.action }
        }
        $title = if ($h.profile) { "$actCn：$([string]$h.profile)" } elseif ($h.detail) { "$actCn：$(Cut-Text ([string]$h.detail) 60)" } else { $actCn }
        $det = @()
        if ($h.source -and $h.target) { $det += "$(Split-Path ([string]$h.source) -Leaf) → $(Split-Path ([string]$h.target) -Leaf)" }
        if ($h.count) { $det += "$($h.count) 個檔案" }
        if ($h.bytes) {
            $kb = [double]$h.bytes / 1KB
            $det += $(if ($kb -ge 1024) { "$([Math]::Round($kb/1024, 1)) MB" } else { "$([Math]::Round($kb)) KB" })
        }
        $st = 'ok'
        if ($h.status -match 'fail|error') { $st = 'fail' } elseif ($h.status -match 'warn|partial') { $st = 'warn' }
        $items += [pscustomobject]@{ tool = 'agents-cfg-manager'; title = (Cut-Text $title 90); detail = ($det -join '，')
            time = (ConvertTo-TimeMs ([string]$h.time)); status = $st }
    }

    $items = @($items | Where-Object { $_.time -gt 0 } | Sort-Object { [long]$_.time } -Descending)
    # tools：會回報工作的工具與各自最近一次（不受 limit 影響，某個工具工作很多時也不會擠掉別的）
    $tools = foreach ($id in 'build-runner', 'git-ref-manager', 'agents-cfg-manager') {
        $mine = @($items | Where-Object { $_.tool -eq $id })
        $last = if ($mine.Count) { $mine[0] } else { $null }   # 直接放空管線會變成 {}，前端會當成有記錄
        [pscustomobject]@{ id = $id; last = $last }
    }
    $mine = @($items | Where-Object { $_.time -ge $today })
    $view = [pscustomobject]@{ ok = $true; result = @($items | Select-Object -First $Limit); tools = @($tools)
        today = [pscustomobject]@{ total = $mine.Count; warn = @($mine | Where-Object status -EQ 'warn').Count; fail = @($mine | Where-Object status -EQ 'fail').Count; stopped = @($mine | Where-Object status -EQ 'stopped').Count } }
    $script:ActivityCache = @{ Stamp = $stamp; View = $view }
    return $view
}

# ui-kit.css 第一行的版本（「/* ui-kit 4.0.0 — …」）；依檔案時間快取，輪詢時不重複讀檔
$script:UiKitVersionCache = @{}
function Get-UiKitVersion([string]$CssPath) {
    try {
        $fi = New-Object System.IO.FileInfo $CssPath
        if (-not $fi.Exists) { return '' }
        $hit = $script:UiKitVersionCache[$CssPath]
        if ($hit -and $hit.Ticks -eq $fi.LastWriteTimeUtc.Ticks) { return $hit.Version }
        $buf = New-Object char[] 400
        $sr = New-Object System.IO.StreamReader($CssPath, [System.Text.Encoding]::UTF8)
        try { $n = $sr.Read($buf, 0, $buf.Length) } finally { $sr.Dispose() }
        $head = [string]::new($buf, 0, $n)
        $ver = if ($head -match 'ui-kit\s+v?(\d+\.\d+\.\d+)') { $Matches[1] } else { '' }
        $script:UiKitVersionCache[$CssPath] = @{ Ticks = $fi.LastWriteTimeUtc.Ticks; Version = $ver }
        return $ver
    } catch { return '' }
}

# 工具用的 ui-kit 版本：預設在 ui\，tool.json 的 uiKitTarget 可指定別的資料夾（與 Sync-UiKit.ps1 相同）
function Get-ToolUiKitVersion($t) {
    if (-not $t.Installed -or -not $t.Dir -or $t.Source -eq 'link') { return '' }
    $rel = if ($t.Manifest.uiKitTarget) { ([string]$t.Manifest.uiKitTarget) -replace '/', '\' } else { 'ui' }
    return Get-UiKitVersion (Join-Path (Join-Path $t.Dir $rel) 'ui-kit.css')
}

# 回應工具清單。有工具可能在 Hub 外執行時，先在背景問完再回應
function Send-ToolsView($ctx, [hashtable]$Reply) {
    $tools = @(Get-Tools)
    $probes = Start-ToolProbes $tools
    if (-not $probes.Count) {
        $Reply.tools = Get-ToolsView $tools @{}
        Send-JsonRaw $ctx ([pscustomobject]$Reply)
        return
    }
    $ctx.Deferred = @{ State = @{ Probes = $probes; Reply = $Reply }; Poll = {
        param($s, $c)
        $health = Step-ToolProbes $s.Probes
        if ($null -eq $health) { return $false }
        $s.Reply.tools = Get-ToolsView @(Get-Tools) $health   # 等待期間清單可能變了，重新讀
        Send-JsonRaw $c ([pscustomobject]$s.Reply)
        return $true
    } }
}

function Get-ToolsView($Tools, [hashtable]$Health) {
    $out = @()
    $external = @{}
    foreach ($t in $Tools) {
        $running = $null
        $local = $t.Installed -and $t.Source -ne 'link'
        if ($local) { $running = Get-ToolStatus $t $Health }
        if ($running -and -not $running.managed) { $external[$t.Id] = $running.url }
        if ($running) { $script:ToolStartErrors.Remove($t.Id); $script:ToolCrashes.Remove($t.Id) }   # 已經能用了，之後關閉時不要再顯示舊的失敗
        $dataPath = $null
        if ($t.Source -in 'catalog','managed','bundled') { $dataPath = Get-OfficialToolDataPath $t.Id }
        # 「清除資料」只在資料夾真的存在時提供
        if (-not $dataPath -or -not [IO.Directory]::Exists($dataPath)) { $dataPath = $null }   # 沒有輸出的函式結果會變成 {}，要明確設成 $null
        $out += [pscustomobject]@{
            id        = $t.Id
            name      = $t.Name
            version   = $t.Version
            installed = $t.Installed
            canUpdate = $local -and $script:OfficialToolNames.Contains($t.Id)
            held      = [bool]$t.Held                      # 使用者選定、停在這一版（不提醒更新）
            bundledVersion = [string]$t.BundledVersion     # 工具資料夾內附的版本
            # 官方工具的 GitHub repo（管理工具「⋯」選單的「在 GitHub 查看」）
            repo      = $(if ($script:ToolReleaseRepos.ContainsKey($t.Id)) { [string]$script:ToolReleaseRepos[$t.Id] } else { $null })
            source    = $t.Source
            hidden    = $t.Hidden
            url       = $t.Url
            path      = $t.ImportPath
            dataPath  = $dataPath
            icon      = [string]$t.Manifest.icon
            customIcon = $t.CustomIcon
            error     = $t.Error
            runtime   = if ($t.Installed) { [string]$t.Manifest.runtime.kind } else { '' }
            runtimeDetail = if ($local) { Get-RuntimeDetail $t } else { '' }
            web       = [bool]($t.Installed -and $t.Manifest.web)
            cli       = [bool]($t.Installed -and $t.Manifest.cli)
            desc      = if ($t.Installed) { [string]$t.Manifest.description } else { '' }
            port      = if ($t.Installed -and $t.Manifest.web) { [int]$t.Manifest.web.defaultPort } else { 0 }
            running   = $running
            unanswered = [bool](-not $running -and $Health[$t.Id].unanswered)   # 預設 port 上的程式沒有回應，不能確定有沒有在執行
            crash     = $(if (-not $running -and $script:ToolCrashes.ContainsKey($t.Id)) { [pscustomobject]@{ time = $script:ToolCrashes[$t.Id].At; code = $script:ToolCrashes[$t.Id].Code } } else { $null })
            startError = $(if (-not $running -and $script:ToolStartErrors.ContainsKey($t.Id)) { $e = $script:ToolStartErrors[$t.Id]; [pscustomobject]@{ time = $e.At; message = $e.Message; log = $e.Log } } else { $null })
            jobs      = $(if ($running -and $script:JobToolIds -contains $t.Id) { , @(Get-ActiveJobs $t.Id) } else { $null })   # $null＝這個工具不會回報
            jobsInfo  = $(if ($running -and $script:JobToolIds -contains $t.Id) { Get-JobsInfo $t.Id } else { $null })
            uiKit     = $(if ($local) { Get-ToolUiKitVersion $t } else { '' })
        }
    }
    $script:ExternalToolUrls = $external
    return , $out
}

# ---------------- HTTP 基礎（HttpListener，與 Git-Ref-Manager-Web 同模式） ----------------
$script:MaxBodyChars = 1048576
$script:Shutdown = $false

function Read-ClientRequest($hctx) {
    # HttpListener（Windows 內建 http.sys）已處理好連線；這裡只轉成路由使用的格式。
    # 不自己開 socket：有些電腦的端點防護會切斷 powershell.exe 自己開的連線（ERR_CONNECTION_RESET）。
    $r = $hctx.Request
    $headers = @{}
    foreach ($k in @($r.Headers.AllKeys)) { if ($k) { $headers[$k.ToLowerInvariant()] = [string]$r.Headers[$k] } }
    [pscustomobject]@{ Method = [string]$r.HttpMethod; RawUrl = [string]$r.RawUrl; Headers = $headers; Body = '' }
}

# 讀請求內容。主迴圈會等，所以只在標頭檢查通過後讀，而且最多等 2 秒（頁面送來的內容都在本機，馬上就到齊）；逾時擲例外，由呼叫端切斷連線
function Read-RequestBody($Request) {
    if (-not $Request.HasEntityBody) { return '' }
    $deadline = (Get-Date).AddSeconds(2)
    $buf = New-Object byte[] 65536
    $all = New-Object IO.MemoryStream
    while ($all.Length -le $script:MaxBodyChars * 4) {   # UTF-8 一個字最多 4 bytes，超過就一定超過字數上限
        $read = $Request.InputStream.ReadAsync($buf, 0, $buf.Length)
        if (-not $read.Wait([Math]::Max(0, [int]($deadline - (Get-Date)).TotalMilliseconds))) { throw '請求內容沒有送完' }
        if ($read.Result -le 0) { break }
        $all.Write($buf, 0, $read.Result)
    }
    return [Text.Encoding]::UTF8.GetString($all.ToArray()).TrimStart([char]0xFEFF)
}

# 送出中的回應。寫入在背景進行，主迴圈不等：對方已經斷線時，Windows 要約 10 秒才放棄，
# 同步寫會讓整個 Hub 跟著停住。慢但正常的連線照常送完，不設時限。
$script:Sending = New-Object Collections.ArrayList

function Complete-Response($s) {
    try { $s.Stream.EndWrite($s.Async) } catch { }   # 對方中途斷線
    try { $s.Response.Close() } catch { try { $s.Response.Abort() } catch { } }
}

# 主迴圈每一輪呼叫一次：收掉已經送完的回應
function Step-SendingResponses {
    for ($i = $script:Sending.Count - 1; $i -ge 0; $i--) {
        $s = $script:Sending[$i]
        if (-not $s.Async.IsCompleted) { continue }
        $script:Sending.RemoveAt($i)
        Complete-Response $s
    }
}

function Send-Response($hctx, [int]$code, [string]$contentType, [byte[]]$bodyBytes, [bool]$FrameSelf = $false) {
    if (-not $bodyBytes) { $bodyBytes = [byte[]]@() }
    # Hub 是頂層頁面：frame-ancestors 'none'；iframe 載入本機工具 port 用 frame-src 放行。
    # 元件範例頁（/kit-demo/）例外：只允許被 Hub 自己（同 origin）嵌入。
    $ancestors = if ($FrameSelf) { "'self'" } else { "'none'" }
    $csp = "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; frame-src 'self' http://127.0.0.1:* http://localhost:*; base-uri 'none'; form-action 'none'; frame-ancestors $ancestors"
    $resp = $hctx.Response
    $started = $false
    try {
        $resp.StatusCode = $code
        $resp.ContentType = $contentType
        $resp.KeepAlive = $false
        $resp.Headers.Add('Cache-Control', 'no-store')
        $resp.Headers.Add('X-Content-Type-Options', 'nosniff')
        $resp.Headers.Add('Content-Security-Policy', $csp)
        $resp.Headers.Add('Referrer-Policy', 'no-referrer')
        # 請瀏覽器給這個 origin 獨立的執行緒：工具畫面忙碌時 Hub 不會跟著停住
        $resp.Headers.Add('Origin-Agent-Cluster', '?1')
        $resp.ContentLength64 = $bodyBytes.Length
        if ($bodyBytes.Length -gt 0) {
            $stream = $resp.OutputStream
            $async = $stream.BeginWrite($bodyBytes, 0, $bodyBytes.Length, $null, $null)
            [void]$script:Sending.Add(@{ Response = $resp; Stream = $stream; Async = $async })
            $started = $true   # 送完後由 Step-SendingResponses 關閉
        }
    } finally {
        if (-not $started) { try { $resp.Close() } catch { } }
    }
}

function Send-Text($ctx, [int]$code, [string]$text) {
    $ctx.Code = $code
    $ctx.Type = 'text/plain; charset=utf-8'
    $ctx.Bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
}

function Send-JsonRaw($ctx, $obj, [int]$code = 200) {
    $ctx.Code = $code
    $ctx.Type = 'application/json; charset=utf-8'
    $ctx.Bytes = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $obj -Depth 10 -Compress))
}

function Read-JsonBody($req) {
    if ([System.String]::IsNullOrWhiteSpace($req.Body)) { return [pscustomobject]@{} }
    try { return ConvertFrom-Json $req.Body } catch { throw @{ code = 'BAD_JSON'; message = "JSON 格式錯誤：$($_.Exception.Message)" } }
}

function Get-StaticFile([string]$path) {
    $map = [ordered]@{
        '/'            = @('index.html', 'text/html; charset=utf-8', $script:UiDir)
        '/index.html'  = @('index.html', 'text/html; charset=utf-8', $script:UiDir)
        '/app.js'      = @('app.js', 'application/javascript; charset=utf-8', $script:UiDir)
        '/hub.css'     = @('hub.css', 'text/css; charset=utf-8', $script:UiDir)
        '/tool-theme.css' = @('tool-theme.css', 'text/css; charset=utf-8', $script:UiDir)
        '/hub-bg.js'   = @('hub-bg.js', 'application/javascript; charset=utf-8', $script:UiDir)
        '/hub-icons.js' = @('hub-icons.js', 'application/javascript; charset=utf-8', $script:UiDir)
        '/ui-kit.css'  = @('ui-kit.css', 'text/css; charset=utf-8', $script:KitDir)
        '/tb-theme.js' = @('tb-theme.js', 'application/javascript; charset=utf-8', $script:KitDir)
        '/tb-icons.js' = @('tb-icons.js', 'application/javascript; charset=utf-8', $script:KitDir)
        '/tb-kit.js'   = @('tb-kit.js', 'application/javascript; charset=utf-8', $script:KitDir)
        '/tb-dirpicker.js' = @('tb-dirpicker.js', 'application/javascript; charset=utf-8', $script:KitDir)
        # 元件範例頁（ui-kit\demo）：示範頁用 ../ui-kit.css 等相對路徑，剛好對到上面的根路徑
        '/kit-demo/demo.html' = @('demo.html', 'text/html; charset=utf-8', (Join-Path $script:KitDir 'demo'))
        '/kit-demo/demo.css'  = @('demo.css', 'text/css; charset=utf-8', (Join-Path $script:KitDir 'demo'))
        '/kit-demo/demo.js'   = @('demo.js', 'application/javascript; charset=utf-8', (Join-Path $script:KitDir 'demo'))
        '/favicon.svg' = @('favicon.svg', 'image/svg+xml', $script:UiDir)
    }
    if (-not $map.Contains($path)) { return $null }
    $entry = $map[$path]
    $file = Join-Path ([string]$entry[2]) ([string]$entry[0])
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    [pscustomobject]@{ Type = [string]$entry[1]; Bytes = [System.IO.File]::ReadAllBytes($file) }
}

# ---------------- 安全（TOOL-SPEC 第 5 節，Hub 只接受自己的 Origin） ----------------
# 只接受 POST 的路徑（/api/settings 兩種都可以），其他路徑只接受 GET。新增 POST 路徑時要加在這裡，security_test.py 會檢查
$script:PostPaths = @('/api/settings/reset', '/api/cleanup/preview', '/api/cleanup/execute', '/api/tools/library', '/api/tools/folder', '/api/tools/folder/cancel',
    '/api/tools/icon/favicon', '/api/tools/embed-check', '/api/tools/update/check', '/api/tools/update/pick', '/api/tools/update/apply', '/api/tools/update/cancel',
    '/api/tools/update/all', '/api/tools/start', '/api/tools/stop', '/api/tools/jobs/refresh', '/api/python/check', '/api/focus', '/api/shutdown')
function Get-AllowedMethods([string]$Path) {
    if ($Path -eq '/api/settings') { return 'GET, POST' }
    if ($script:PostPaths -contains $Path) { return 'POST' }
    return 'GET'
}

function Test-RequestAllowed($req) {
    $selfHosts = @("127.0.0.1:$Port", "localhost:$Port")
    $hostHdr = [string]$req.Headers['host']
    if (-not ($selfHosts -contains $hostHdr.ToLowerInvariant())) {
        return @{ Status = 403; Code = 'FORBIDDEN_HOST'; Message = "不允許的 Host：$hostHdr" }
    }
    $method = ([string]$req.Method).ToUpperInvariant()
    $allow = Get-AllowedMethods ($req.RawUrl -split '\?')[0]
    if ($method -eq 'GET' -and $allow -ne 'POST') { return $null }
    # HEAD 也不支援：路由只分 GET 和 POST，放行的話會不經下面的檢查就執行 POST 的動作
    if ($method -ne 'POST') {
        return @{ Status = 405; Code = 'METHOD_NOT_ALLOWED'; Message = "不支援的方法：$method"; Allow = $allow }
    }
    if ([string]$req.Headers['x-toolbox-request'] -ne '1') {
        return @{ Status = 403; Code = 'MISSING_TOOLBOX_HEADER'; Message = '缺少 X-Toolbox-Request 標頭' }
    }
    $origin = [string]$req.Headers['origin']
    if ($origin) {
        $allowed = @("http://127.0.0.1:$Port", "http://localhost:$Port")
        if (-not ($allowed -contains $origin.ToLowerInvariant())) {
            return @{ Status = 403; Code = 'FORBIDDEN_ORIGIN'; Message = "不允許的來源：$origin" }
        }
    }
    $ct = [string]$req.Headers['content-type']
    if (-not $ct.ToLowerInvariant().StartsWith('application/json')) {
        return @{ Status = 415; Code = 'UNSUPPORTED_MEDIA_TYPE'; Message = 'Content-Type 必須是 application/json' }
    }
    return $null
}

# ---------------- API 路由 ----------------
function Get-UpdatableTool([string]$Id) {
    Assert-ToolNotRemoving $Id
    if ($Id -ceq 'dev-toolbox') {
        return [pscustomobject]@{ Id = $Id; Version = [string]$script:HubManifest.version; Dir = $HubRoot; Name = 'Hub' }
    }
    $tool = @(Get-Tools | Where-Object { $_.Id -ceq $Id -and $_.Source -in 'bundled','managed','catalog','import' })
    if ($tool.Count -ne 1 -or (-not $tool[0].Installed -and $tool[0].Source -ne 'catalog') -or -not $script:OfficialToolNames.Contains($Id)) {
        throw @{ code = 'NO_UPDATE_SOURCE'; message = '找不到可更新的工具。' }
    }
    return $tool[0]
}

# 目前版本（或留在本機的資料）已經過了資料升級的界線（Tool-Updates.ps1 的 $ToolDataFloor），就不能裝更早的版本
function Get-ToolVersionBlock($Tool, [string]$Version) {
    $floor = $script:ToolDataFloor[$Tool.Id]
    if (-not $floor -or (ConvertTo-ToolVersion $Version) -ge [version]$floor.version) { return '' }
    $current = ConvertTo-ToolVersion $Tool.Version
    if ($current) { if ($current -ge [version]$floor.version) { return $floor.reason }; return '' }
    if (Get-OfficialToolDataPath $Tool.Id) { return $floor.reason }
    return ''
}

# 刪除工具的資料夾：檔案可能很多，在背景做。期間不能啟動、安裝或移除這個工具（Assert-ToolNotRemoving）
$script:ToolRemoving = @{}
function Start-ToolRemoval([string]$Root, [string]$Id, [switch]$Uninstall) {
    $script:ToolRemoving[$Id] = $true
    return @{ Id = $Id; Uninstall = [bool]$Uninstall; Task = (Start-HubTask {
        param($dir, $root, $id)
        foreach ($f in 'Tool-Updates.ps1', 'Tool-Library.ps1') { . (Join-Path $dir $f) }
        Remove-HubDirectory $root $id
    } @($PSScriptRoot, $Root, $Id)) }
}

function Step-ToolRemoval($St) {
    try { if ($null -eq (Step-HubTask $St.Task)) { return $false } }
    catch { $script:ToolRemoving.Remove($St.Id); throw }
    $script:ToolRemoving.Remove($St.Id)
    if ($St.Uninstall) {
        $script:ToolUpdateOffers.Remove($St.Id)
        $library = Get-ToolLibrary
        $library.hidden = @($library.hidden | Where-Object { $_ -cne $St.Id })
        Save-ToolLibrary $library
    }
    return $true
}

function Assert-ToolNotRemoving([string]$Id) {
    if ($script:ToolRemoving.ContainsKey($Id)) { throw @{ code = 'TOOL_BUSY'; message = '正在刪除這個工具的檔案，請等它完成。' } }
}

# 解除安裝和清除資料會回傳還在進行的刪除（Step-ToolRemoval），其他操作當場做完
function Update-ToolLibrary($Body) {
    $library = Get-ToolLibrary
    $id = [string]$Body.id
    $tool = Get-Tools | Where-Object Id -CEQ $id | Select-Object -First 1
    switch ($Body.action) {
        'import' {
            $path = ([string]$Body.path).Trim().Trim('"')
            if ($path -notmatch '^[A-Za-z]:[\\/]') { throw '請指定本機工具資料夾的完整路徑。' }
            $path = [IO.Path]::GetFullPath($path)
            $manifest = Read-ImportedTool $path
            $existing = Get-Tools | Where-Object Id -CEQ $manifest.id | Select-Object -First 1
            if ($existing -and $existing.Source -ne 'catalog') { throw 'Hub 已有相同 ID 的工具。' }
            Assert-ToolIdle $manifest.id   # 同一個工具正在從官方清單安裝
            $library.imports = @($library.imports) + @{ id = $manifest.id; name = $manifest.name; path = $path }
        }
        'link' {
            if ($id -and $tool.Source -ne 'link') { throw '找不到這個網站連結。' }
            $name = ([string]$Body.name).Trim()
            $desc = ([string]$Body.description).Trim()
            $icon = ([string]$Body.icon).Trim()
            if (-not $name -or $name.Length -gt 60 -or $desc.Length -gt 200 -or $icon -notin '','external-link','file-code','terminal','bookmark','book','settings') {
                throw '請檢查名稱、簡介和圖示。'
            }
            if (-not $id) { $id = 'link-' + [guid]::NewGuid().ToString('N') }
            $link = @{ id = $id; name = $name; url = ConvertTo-ToolLink ([string]$Body.url); description = $desc; icon = $icon }
            $updated = $false
            $library.links = @(foreach ($record in $library.links) {
                if ($record.id -ceq $id) { $link; $updated = $true } else { $record }
            })
            if (-not $updated) { $library.links += $link }
        }
        'icon' {
            if (-not $tool -or $tool.Source -eq 'catalog') { throw '找不到可以更換圖示的工具。' }
            switch ([string]$Body.kind) {
                'name' {
                    $v = [string]$Body.value
                    if ($v -cnotmatch '^[a-z0-9][a-z0-9-]{0,39}$') { throw '圖示名稱不正確。' }
                    Remove-ToolIconFiles $id
                    Set-ToolIcon $library $id 'name' $v
                }
                'emoji' {
                    $v = ([string]$Body.value).Trim()
                    # 一個 emoji（可含膚色、ZWJ 組合）最多 16 個 UTF-16 字元；不接受一般文字或控制字元
                    if (-not $v -or $v.Length -gt 16 -or $v -match '[\x00-\x1f<>&"\x27]' -or $v -match '^[\x20-\x7e]+$') { throw '請輸入一個 emoji。' }
                    Remove-ToolIconFiles $id
                    Set-ToolIcon $library $id 'emoji' $v
                }
                'image' {
                    $bytes = $null
                    try { $bytes = [Convert]::FromBase64String([string]$Body.data) } catch { throw '圖片資料不正確。' }
                    [void](Save-ToolIconImage $id $bytes)
                    Set-ToolIcon $library $id 'image' ''
                }
                'reset' {
                    Remove-ToolIconFiles $id
                    Set-ToolIcon $library $id '' ''
                }
                default { throw '不支援的圖示類型。' }
            }
        }
        'visibility' {
            if (-not $tool -or $tool.Source -eq 'catalog' -or $Body.hidden -isnot [bool]) { throw '找不到可設定顯示的工具。' }
            $library.hidden = @($library.hidden | Where-Object { $_ -cne $id })
            if ($Body.hidden) { $library.hidden += $id }
        }
        'remove' {
            if ($tool.Source -notin 'import','link') { throw '只能移除匯入的工具或網站連結。' }
            if ($tool.Source -eq 'import' -and $script:ToolProcs.ContainsKey($id)) { throw '請先停止工具再移除。' }
            Assert-ToolIdle $id
            $library.imports = @($library.imports | Where-Object id -CNE $id)
            $library.links = @($library.links | Where-Object id -CNE $id)
            $library.hidden = @($library.hidden | Where-Object { $_ -cne $id })
            Remove-ToolIconFiles $id
            Set-ToolIcon $library $id '' ''
        }
        'uninstall' {
            if ($Body.confirm -isnot [bool] -or -not $Body.confirm -or $tool.Source -ne 'managed') { throw '只能解除安裝由 Hub 下載的工具。' }
            Assert-ToolIdle $id
            if (Get-ToolStatus $tool -Strict) { throw '請先關閉工具，再解除安裝。' }
            return (Start-ToolRemoval $ToolUpdateStore $id -Uninstall)
        }
        'clearData' {
            if ($Body.confirm -isnot [bool] -or -not $Body.confirm -or $tool.Source -notin 'catalog','managed','bundled' -or -not (Get-OfficialToolDataPath $id)) {
                throw '只能清除官方工具的預設資料目錄。'
            }
            if ([string]$Body.path -cne (Get-OfficialToolDataPath $id)) { throw '資料目錄已變更，請重新確認。' }
            $dataPrefix = ([IO.Path]::GetFullPath($Body.path)).TrimEnd('\') + '\'
            foreach ($protected in @($InstallationRoot, $ToolUpdateStore, $script:DataDir, $tool.Dir)) {
                if ($protected -and ([IO.Path]::GetFullPath($protected).TrimEnd('\') + '\').StartsWith($dataPrefix, [StringComparison]::OrdinalIgnoreCase)) {
                    throw '資料目錄包含 Hub 或工具的程式檔，請手動處理。'
                }
            }
            Assert-ToolIdle $id
            if (Get-ToolStatus $tool -Strict) { throw '請先關閉工具，再清除資料。' }
            return (Start-ToolRemoval (Get-ToolDataRoot) $id)
        }
        default { throw '不支援的工具管理操作。' }
    }
    Save-ToolLibrary $library
}


# ---------------- 資料夾選擇視窗（獨立 STA 行程） ----------------
# 選擇視窗開在另一個 powershell.exe：Hub 主迴圈不會被卡住，取消時直接結束那個行程。
# 先顯示一個置頂、幾乎透明的擁有者視窗，選擇視窗屬於它，所以一定在最上層（不會躲在瀏覽器後面）。
$script:FolderPicker = $null
$script:FolderPickerScript = @'
param([string]$OutFile)
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()
$owner = New-Object System.Windows.Forms.Form
$owner.ShowInTaskbar = $false
$owner.TopMost = $true
$owner.FormBorderStyle = 'None'
$owner.StartPosition = 'CenterScreen'
$owner.Size = New-Object System.Drawing.Size(1, 1)
$owner.Opacity = 0.01
$owner.Text = 'Dev-Toolbox'
$owner.Show()
$owner.Activate()
$picker = New-Object System.Windows.Forms.FolderBrowserDialog
$picker.Description = '選擇包含 tool.json 的工具資料夾'
$picker.ShowNewFolderButton = $false
$path = ''
try { if ($picker.ShowDialog($owner) -eq 'OK') { $path = $picker.SelectedPath } }
finally { $picker.Dispose(); $owner.Close(); $owner.Dispose() }
[IO.File]::WriteAllText($OutFile, $path, (New-Object Text.UTF8Encoding $false))
'@

function Start-FolderPicker {
    if ($script:FolderPicker -and -not $script:FolderPicker.Proc.HasExited) {
        throw @{ code = 'PICKER_OPEN'; message = '資料夾選擇視窗已經開著（可能在其他視窗後面）。' }
    }
    $out = Join-Path ([IO.Path]::GetTempPath()) ('dev-toolbox-folder-' + [guid]::NewGuid().ToString('N') + '.txt')
    $script = Join-Path ([IO.Path]::GetTempPath()) ('dev-toolbox-picker-' + $PID + '.ps1')
    # 腳本含中文：寫成 UTF-8 with BOM，Windows PowerShell 5.1 才會正確讀取
    [IO.File]::WriteAllText($script, $script:FolderPickerScript, (New-Object Text.UTF8Encoding $true))
    $p = Start-Process -FilePath 'powershell.exe' -PassThru -WindowStyle Hidden -ArgumentList @(
        '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $script), '-OutFile', ('"{0}"' -f $out))
    $script:FolderPicker = @{ Proc = $p; Out = $out; Deadline = (Get-Date).AddMinutes(10) }
    return $script:FolderPicker
}

function Step-FolderPicker($St) {
    $St.Proc.Refresh()
    if (-not $St.Proc.HasExited) {
        if ((Get-Date) -lt $St.Deadline) { return $null }
        try { $St.Proc.Kill() } catch { }
    }
    $path = ''
    if (Test-Path -LiteralPath $St.Out) {
        try { $path = [IO.File]::ReadAllText($St.Out).Trim() } catch { }
        Remove-Item -LiteralPath $St.Out -Force -ErrorAction SilentlyContinue
    }
    if ($script:FolderPicker -eq $St) { $script:FolderPicker = $null }
    return @{ path = $path; cancelled = -not $path }
}

function Stop-FolderPicker {
    $st = $script:FolderPicker
    if ($st) { try { if (-not $st.Proc.HasExited) { $st.Proc.Kill() } } catch { } }
}

# ---------------- 背景工作 ----------------
# 會花時間的事（執行 python、刪除檔案）放到另一個 runspace，用 Step-HubTask 收結果：
# 還在跑回傳 $null，完成回傳 @{ Data = 輸出 }，失敗擲出最裡面的錯誤訊息
function Start-HubTask([scriptblock]$Script, [object[]]$Arguments) {
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript("`$ErrorActionPreference = 'Stop'; & { $Script } @args")
    foreach ($a in $Arguments) { [void]$ps.AddArgument($a) }
    return @{ PS = $ps; Async = $ps.BeginInvoke() }
}

function Step-HubTask($Job) {
    try { return (Step-BackgroundRest $Job) } catch { throw (Get-ErrorMessage $_) }
}

# ---------------- 背景網路請求（檢查更新時不卡住 Hub） ----------------
function Start-BackgroundRest([string]$Uri, $Headers, [int]$TimeoutSec = 12) {
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({
        param($u, $h, $t)
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        # Windows PowerShell 5.1 的 Invoke-RestMethod 會把 JSON 陣列當成「一個」物件送出；
        # 先存變數再輸出才會展開成每一筆 Release（否則整串被當成一筆，更新檢查永遠找不到新版）
        $r = Invoke-RestMethod -Uri $u -Headers $h -TimeoutSec $t
        $r
    }).AddArgument($Uri).AddArgument($Headers).AddArgument($TimeoutSec)
    return @{ PS = $ps; Async = $ps.BeginInvoke() }
}

# GitHub Releases 查詢：帶 If-None-Match（ETag），沒變動時不用重傳整份清單。
# 未登入每小時只能查 60 次，而且 304 也算一次（GitHub 只對有登入的請求免計），
# 所以結果存檔、一小時內不重查，重開 Hub 也沿用；使用者按「檢查更新」才提早重查。
# 回傳 @{ etag; releases } 或 @{ notModified } 或 @{ httpError; remaining; reset }；連線失敗 throw。
$script:ReleaseCache = @{}   # repo → @{ ETag; Releases; At }
# 同時在背景先抓好比目前版本新的 Release manifest（最多 5 個），主迴圈挑版本時直接用快取，不會被下載卡住
$script:ToolManifestCache = @{}   # manifest 網址 → 內容（抓不到記成 'fail'）
$script:ReleaseCacheMinutes = 60
$script:ReleaseForceSeconds = 60       # GitHub 自己也快取 60 秒，更密集的手動檢查只會浪費次數
$script:GitHubBlockedUntil = $null     # 次數用完時記下恢復時間，在那之前不再送出查詢
$script:ReleaseCacheFile = Join-Path $script:DataDir 'release-cache.json'

function Read-ReleaseCache {
    if (-not [IO.File]::Exists($script:ReleaseCacheFile)) { return }
    try {
        $j = Read-JsonFile $script:ReleaseCacheFile
        if ($j.version -ne 1) { return }
        foreach ($r in @($j.repos)) {
            if ($r.repo -notin $script:ToolReleaseRepos.Values) { continue }
            $script:ReleaseCache[[string]$r.repo] = @{ ETag = [string]$r.etag; Releases = @($r.releases); At = [DateTimeOffset]::FromUnixTimeSeconds([long]$r.at).LocalDateTime }
        }
        foreach ($m in @($j.manifests)) { if ($m.url -and $m.data -is [pscustomobject]) { $script:ToolManifestCache[[string]$m.url] = $m.data } }
    } catch {
        # 檔案損毀：當作沒有快取，下次查詢會重寫
        $script:ReleaseCache = @{}; $script:ToolManifestCache = @{}
    }
}

# 只存挑選版本用得到的欄位；存不進去不影響檢查更新
function Save-ReleaseCache {
    $tmp = "$($script:ReleaseCacheFile).$PID.tmp"
    try {
        $repos = foreach ($k in $script:ReleaseCache.Keys) {
            $c = $script:ReleaseCache[$k]
            [pscustomobject]@{ repo = $k; etag = $c.ETag; at = ([DateTimeOffset]$c.At).ToUnixTimeSeconds(); releases = @($c.Releases) }
        }
        $manifests = foreach ($k in $script:ToolManifestCache.Keys) {
            if ($script:ToolManifestCache[$k] -is [pscustomobject]) { [pscustomobject]@{ url = $k; data = $script:ToolManifestCache[$k] } }
        }
        $json = ConvertTo-Json ([pscustomobject]@{ version = 1; repos = @($repos); manifests = @($manifests) }) -Depth 8 -Compress
        [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $script:ReleaseCacheFile -Force
    } catch {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}

function Select-ReleaseFields($Releases) {
    foreach ($r in @($Releases)) {
        [pscustomobject]@{ tag_name = [string]$r.tag_name; draft = [bool]$r.draft; prerelease = [bool]$r.prerelease
            html_url = [string]$r.html_url; published_at = [string]$r.published_at; body = [string]$r.body
            assets = @(foreach ($a in @($r.assets)) { if ($a) { [pscustomobject]@{ name = $a.name; state = $a.state; size = $a.size; digest = $a.digest; label = $a.label } } }) }
    }
}

# 比目前版本新的最新一版，manifest 的狀態：ready／missing／fail。
# missing（例如剛解除安裝、目前版本變低）要立刻重查，否則挑版本時會在主迴圈下載，Hub 會卡住；
# fail 是上次下載失敗，過幾分鐘再試。
function Get-ReleaseManifestState($Cache, [string]$Repo, [string]$Id, [string]$Current) {
    $best = ConvertTo-ToolVersion $Current
    if (-not $best) { $best = [version]'0.0.0' }
    $rel = $null
    foreach ($r in @($Cache.Releases)) {
        if ($r.draft -or $r.prerelease -or $r.tag_name -cnotmatch '^v(.+)$') { continue }
        $v = ConvertTo-ToolVersion $Matches[1]
        if ($v -and $v -gt $best) { $best = $v; $rel = $r }
    }
    if (-not $rel) { return 'ready' }
    $name = "$Id-$best.update.json"
    $asset = @($rel.assets | Where-Object { $_.name -ceq $name })
    if ($asset.Count -ne 1 -or $asset[0].state -ne 'uploaded') { return 'ready' }   # 沒有可用的 manifest，重查也一樣
    $m = $script:ToolManifestCache["https://github.com/$Repo/releases/download/v$best/$name"]
    if ($m -is [pscustomobject]) { return 'ready' }
    if ($m) { return 'fail' }
    return 'missing'
}

# 正式版清單（新到舊），更新說明視窗用；草稿與預覽版不列
function Get-ReleaseHistory($Releases) {
    $rows = foreach ($r in @($Releases)) {
        if ($r.draft -or $r.prerelease -or $r.tag_name -cnotmatch '^v(.+)$') { continue }
        $v = ConvertTo-ToolVersion $Matches[1]
        if (-not $v) { continue }
        $notes = [string]$r.body
        [pscustomobject]@{ sort = $v; version = $v.ToString(); date = [string]$r.published_at
            notes = $notes.Substring(0, [Math]::Min($notes.Length, 20000))
            page = $(if ([string]$r.html_url -match '^https://github\.com/') { [string]$r.html_url } else { '' }) }
    }
    return @($rows | Sort-Object sort -Descending | Select-Object version, date, notes, page)
}

# 這一版有沒有 Hub 能安裝的套件（只看附件清單；細節在選定後由 Select-ToolRelease 檢查）
function Test-ReleasePackage($Release, [string]$Id, [string]$Version) {
    $assets = @($Release.assets | Where-Object { $_.state -eq 'uploaded' })
    if (@($assets | Where-Object { $_.name -ceq "$Id-$Version.update.json" }).Count) { return $true }
    return [bool]@($assets | Where-Object { $_.name -ceq "$Id-$Version.zip" -and $_.label -cmatch '^min-hub=' }).Count
}

# 只抓一個 Release 的 manifest（背景；不算 GitHub API 次數）
function Start-ManifestFetch($Asset, [string]$Url) {
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({
        param($dir, $asset, $url)
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        . (Join-Path $dir 'Tool-Updates.ps1')
        return @{ manifest = (Read-ToolReleaseManifest $asset $url) }
    }).AddArgument($PSScriptRoot).AddArgument($Asset).AddArgument($Url)
    return @{ PS = $ps; Async = $ps.BeginInvoke() }
}

function Get-GitHubLimitMessage {
    $at = if ($script:GitHubBlockedUntil) { "，約 $($script:GitHubBlockedUntil.ToString('HH:mm')) 後恢復。" } else { '，請稍後再試。' }
    return "GitHub 查詢次數已達上限（未登入每小時 60 次）$at"
}

Read-ReleaseCache

function Start-ReleaseQuery([string]$Uri, [string]$ETag, [int]$TimeoutSec = 12, [string]$ToolId = '', [string]$Current = '', [string]$Repo = '') {
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({
        param($u, $etag, $t, $dir, $toolId, $current, $repo)
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $rq = [Net.HttpWebRequest]::Create($u)
        $rq.Timeout = $t * 1000; $rq.ReadWriteTimeout = $t * 1000
        $rq.UserAgent = 'Dev-Toolbox-Hub'; $rq.Accept = 'application/vnd.github+json'
        $rq.Headers['X-GitHub-Api-Version'] = '2022-11-28'
        if ($etag) { $rq.Headers['If-None-Match'] = $etag }
        try { $resp = $rq.GetResponse() }
        catch [Net.WebException] {
            $r = $_.Exception.Response
            if (-not $r) { throw }
            try {
                if ([int]$r.StatusCode -eq 304) { return @{ notModified = $true } }
                return @{ httpError = [int]$r.StatusCode; remaining = [string]$r.Headers['X-RateLimit-Remaining']; reset = [string]$r.Headers['X-RateLimit-Reset'] }
            } finally { $r.Close() }
        }
        try {
            $reader = New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)
            # 存在變數裡（不要直接輸出）：Windows PowerShell 5.1 才不會把陣列當一筆或拆開
            $list = $reader.ReadToEnd() | ConvertFrom-Json
            $etagOut = [string]$resp.Headers['ETag']
        } finally { $resp.Close() }
        $manifests = @{}
        if ($toolId -and $repo) {
            . (Join-Path $dir 'Tool-Updates.ps1')
            $cur = ConvertTo-ToolVersion $current
            if (-not $cur) { $cur = [version]'0.0.0' }
            $newer = foreach ($rel in @($list)) {
                if ($rel.draft -or $rel.prerelease -or $rel.tag_name -cnotmatch '^v(.+)$') { continue }
                $v = ConvertTo-ToolVersion $Matches[1]
                if ($v -and $v -gt $cur) { @{ v = $v; rel = $rel } }
            }
            foreach ($c in @($newer | Sort-Object { $_.v } -Descending | Select-Object -First 5)) {
                $text = $c.v.ToString(); $name = "$toolId-$text.update.json"
                $asset = @($c.rel.assets | Where-Object { $_.name -ceq $name })
                if ($asset.Count -ne 1 -or $asset[0].state -ne 'uploaded') { continue }
                $url = "https://github.com/$repo/releases/download/v$text/$name"
                $m = Read-ToolReleaseManifest $asset[0] $url
                $manifests[$url] = if ($m) { $m } else { 'fail' }
            }
        }
        return @{ etag = $etagOut; releases = @($list); manifests = $manifests }
    }).AddArgument($Uri).AddArgument($ETag).AddArgument($TimeoutSec).AddArgument($PSScriptRoot).AddArgument($ToolId).AddArgument($Current).AddArgument($Repo)
    return @{ PS = $ps; Async = $ps.BeginInvoke() }
}

# 完成回傳 @{ Data }；還在跑回傳 $null；失敗 throw
function Step-BackgroundRest($Job) {
    if (-not $Job.Async.IsCompleted) { return $null }
    try {
        $out = $Job.PS.EndInvoke($Job.Async)
        if ($Job.PS.HadErrors -and $Job.PS.Streams.Error.Count -gt 0) { throw $Job.PS.Streams.Error[0].Exception }
        return @{ Data = @($out) }
    } finally { $Job.PS.Dispose() }
}

# ---------------- 清理舊版（背景掃描／刪除，Hub 不會被卡住；一次只跑一個） ----------------
# 邏輯在 Tool-Cleanup.ps1；這裡只負責背景執行、進度與結果。
$script:CleanupJob = $null

function Start-CleanupJob([string]$Kind, $Items, [bool]$Permanent) {
    $shared = [hashtable]::Synchronized(@{ done = 0; total = 0; label = '' })
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({
        param($dir, $store, $kind, $items, $permanent, $shared)
        $ErrorActionPreference = 'Stop'
        . (Join-Path $dir 'Tool-Updates.ps1')
        . (Join-Path $dir 'Tool-Cleanup.ps1')
        if ($kind -eq 'preview') { Get-ToolCleanupPlan $store $shared }
        else { Invoke-ToolCleanup $store $items $permanent $shared }
    }).AddArgument($PSScriptRoot).AddArgument($script:ToolUpdateStore).AddArgument($Kind).AddArgument($Items).AddArgument($Permanent).AddArgument($shared)
    $script:CleanupJob = @{ Id = [guid]::NewGuid().ToString('N').Substring(0, 12); Kind = $Kind; PS = $ps; Async = $ps.BeginInvoke()
        Shared = $shared; State = 'running'; Result = $null; Error = '' }
}

function Get-CleanupJobView {
    $j = $script:CleanupJob
    if (-not $j) { return $null }
    if ($j.State -eq 'running' -and $j.Async.IsCompleted) {
        try {
            $out = $j.PS.EndInvoke($j.Async)
            if ($j.PS.HadErrors -and $j.PS.Streams.Error.Count -gt 0) { throw $j.PS.Streams.Error[0].Exception }
            $j.Result = @($out) | Select-Object -Last 1
            $j.State = 'done'
        } catch {
            $ex = $_.Exception; while ($ex.InnerException) { $ex = $ex.InnerException }
            $j.Error = $ex.Message; $j.State = 'failed'
        } finally { $j.PS.Dispose() }
    }
    return [pscustomobject]@{ id = $j.Id; kind = $j.Kind; state = $j.State; done = [int]$j.Shared.done; total = [int]$j.Shared.total
        label = [string]$j.Shared.label; result = $j.Result; error = $j.Error }
}

# ---------------- 安裝／更新／切換版本（背景執行，Hub 照常回應；一次只跑一個） ----------------
# 步驟都在 Tool-Install.ps1，由背景 runspace 執行；要碰執行中工具清單的部分由主迴圈的 Step-UpdateJob 代做。
# 不靠頁面輪詢往下走，關掉視窗也會裝完。stage：download → verify → install → done。
# 開始替換檔案（Link.locked）之前都可以取消：Stop-UpdateWork 設 Link.cancel，State 變成 canceled。
$script:UpdateJob = $null

function Get-ErrorMessage($err) {
    if ($err.TargetObject -is [hashtable] -and $err.TargetObject.message) { return [string]$err.TargetObject.message }
    $ex = $err.Exception; while ($ex.InnerException) { $ex = $ex.InnerException }
    return $ex.Message
}

function Start-UpdateJob($Tool, $Offer, [string]$Kind, [bool]$Restart, [switch]$SkipBusy, $Confirmed) {
    $link = [hashtable]::Synchronized(@{ stage = $(if ($Offer.stored) { 'install' } else { 'download' }); received = 0L; total = [long]$Offer.size; ask = $null; answer = $null; skipBusy = [bool]$SkipBusy; skipped = ''; cancel = $false; locked = $false; abort = $null })
    $path = Join-Path ([IO.Path]::GetTempPath()) ('dev-toolbox-dl-' + [guid]::NewGuid().ToString('N') + '.zip')
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({
        param($dir, $Link, $InstallationRoot, $HubRoot, $ToolUpdateStore, $DataDir, $HubPort, $tool, $offer, $kind, $restart, $path)
        $ErrorActionPreference = 'Stop'
        foreach ($f in 'Tool-Updates.ps1', 'Tool-Library.ps1', 'Tool-Install.ps1') { . (Join-Path $dir $f) }
        Invoke-UpdateWork $tool $offer $kind $restart $path
    })
    foreach ($a in $PSScriptRoot, $link, $InstallationRoot, $HubRoot, $script:ToolUpdateStore, $script:DataDir, $Port, $Tool, $Offer, $Kind, $Restart, $path) { [void]$ps.AddArgument($a) }
    $script:UpdateJob = @{ Id = [guid]::NewGuid().ToString('N').Substring(0, 12); Tool = $Tool; Kind = $Kind
        Path = $path; PS = $ps; Async = $ps.BeginInvoke(); Link = $link; Confirmed = $Confirmed; Start = $null; Ask = $null; State = 'running'; Result = $null; Error = ''; EndedAt = $null; Seen = $false }
}

# 工具現在能不能停下來更新：可以回傳空字串，不行回傳原因。先用 Request-JobsFresh 重查過再呼叫
# $Confirmed：單獨更新時使用者在確認視窗看過的 @{ jobs = 工作 id; unknown = 當時就查不到狀態 }，這些不擋
function Get-ToolBusyReason([string]$Id, $Confirmed) {
    if ($script:JobToolIds -cnotcontains $Id) { return '' }   # 不會回報工作的工具，確認視窗已經提醒
    if ((Get-JobsInfo $Id).status -ne 'ok') {
        if ($Confirmed.unknown) { return '' }
        return '查不到目前的工作狀態'
    }
    $jobs = @(Get-ActiveJobs $Id | Where-Object { @($Confirmed.jobs) -cnotcontains [string]$_.id })
    if (-not $jobs.Count) { return '' }
    if ($Confirmed) { return "確認之後又有新的工作（$((@($jobs | Select-Object -First 3).title) -join '、')）" }
    return "有 $($jobs.Count) 個工作在進行"
}

# ---------------- 全部更新：依序一個一個裝，不靠頁面往下走 ----------------
# 每列 state：wait → check（重查工作狀態）→ run → done｜skip｜fail｜cancel；note 是跳過或失敗的原因。
# 還沒安裝的官方工具也用同一份清單（一次安裝多個）
$script:UpdateQueue = $null

function Test-UpdateQueueRunning { return [bool]($script:UpdateQueue -and $script:UpdateQueue.Index -lt $script:UpdateQueue.Rows.Count) }

function Start-UpdateQueue($Items) {
    $rows = @()
    foreach ($item in @($Items)) {
        $t = Get-UpdatableTool ([string]$item.id)
        $offer = $script:ToolUpdateOffers[$t.Id]
        if ($t.Id -ceq 'dev-toolbox' -or @($rows.id) -ccontains $t.Id) { throw @{ code = 'BAD_ARGS'; message = '更新清單不正確' } }
        if (-not $offer -or $offer.current -cne $t.Version -or $offer.offer.version -cne [string]$item.version -or $offer.expires -lt (Get-Date)) {
            throw @{ code = 'UPDATE_EXPIRED'; message = "請重新檢查更新後再安裝（$($t.Name)）。" }
        }
        $rows += [pscustomobject]@{ id = $t.Id; name = [string]$t.Name; from = [string]$t.Version; version = [string]$offer.offer.version; state = 'wait'; note = ''; Offer = $offer.offer; Kind = $(if ($t.Source -eq 'catalog') { 'catalog' } else { 'tool' }) }
    }
    if (-not $rows.Count) { throw @{ code = 'BAD_ARGS'; message = '沒有要安裝或更新的工具' } }
    foreach ($r in $rows) { $script:ToolUpdateOffers.Remove($r.id) }
    $script:UpdateQueue = @{ Id = [guid]::NewGuid().ToString('N').Substring(0, 12); Rows = $rows; Index = 0; Ask = $null; Cancel = $false }
}

# 主迴圈每一輪呼叫一次
function Step-UpdateQueue {
    if (-not (Test-UpdateQueueRunning)) { return }
    $q = $script:UpdateQueue
    $row = $q.Rows[$q.Index]
    if ($q.Cancel -and $row.state -in 'wait', 'check') { $row.state = 'cancel'; $q.Index++; return }
    try {
        switch ($row.state) {
            'wait' {
                $q.Ask = Request-JobsFresh
                $row.state = 'check'
            }
            'check' {
                if (-not (Test-JobsFresh $q.Ask)) { return }
                $t = Get-UpdatableTool $row.id
                $unknown = ''
                $running = if ($row.Kind -eq 'tool') { try { Get-ToolStatus $t -Strict } catch { $unknown = Get-ErrorMessage $_ } }
                $why = if ($unknown) { $unknown } elseif ([string]$t.Version -cne $row.from) { '版本已經變了，請重新檢查更新' }
                    elseif ($script:ToolStarting.ContainsKey($row.id)) { '工具正在啟動' }
                    elseif ($running -and -not $running.managed) { '在 Hub 外啟動，請先關閉' }
                    elseif ($running) { Get-ToolBusyReason $row.id }
                if ($why) { $row.state = 'skip'; $row.note = $why; $q.Index++; return }
                $row.state = 'run'
                Start-UpdateJob $t $row.Offer $row.Kind ([bool]$running) -SkipBusy
            }
            'run' {
                if (Test-UpdateRunning) { return }
                $j = $script:UpdateJob
                if ($j.State -eq 'done') { $row.state = 'done' }
                elseif ($j.State -eq 'canceled') { $row.state = 'cancel' }
                elseif ($j.Link.skipped) { $row.state = 'skip'; $row.note = [string]$j.Link.skipped }
                else { $row.state = 'fail'; $row.note = $j.Error }
                $q.Index++
            }
        }
    } catch { $row.state = 'fail'; $row.note = Get-ErrorMessage $_; $q.Index++ }
}

function Get-UpdateQueueView {
    $q = $script:UpdateQueue
    if (-not $q) { return $null }
    return [pscustomobject]@{ id = $q.Id; running = (Test-UpdateQueueRunning); cancelling = ((Test-UpdateQueueRunning) -and $q.Cancel); rows = @($q.Rows | Select-Object id, name, from, version, state, note) }
}

function Test-UpdateRunning { return [bool]($script:UpdateJob -and $script:UpdateJob.State -eq 'running') }

# 正在換這個工具的版本：這段時間不能啟動、停止或移除它
function Test-ToolSwitching([string]$Id) {
    return ((Test-UpdateRunning) -and $script:UpdateJob.Tool.Id -ceq $Id -and $script:UpdateJob.Link.stage -eq 'install')
}
function Assert-ToolNotSwitching([string]$Id) {
    Assert-ToolNotRemoving $Id
    if (Test-ToolSwitching $Id) { throw @{ code = 'UPDATE_BUSY'; message = '這個工具正在安裝或切換版本，請等它完成。' } }
}

# 移除、解除安裝、清資料：從開始下載到裝完、排在全部更新裡、或正在啟動時都不行
function Assert-ToolIdle([string]$Id) {
    Assert-ToolNotRemoving $Id
    if ((Test-UpdateRunning) -and $script:UpdateJob.Tool.Id -ceq $Id) { throw @{ code = 'UPDATE_BUSY'; message = '這個工具正在下載或安裝，請等它完成。' } }
    if ((Test-UpdateQueueRunning) -and @($script:UpdateQueue.Rows | Where-Object { $_.id -ceq $Id -and $_.state -in 'wait', 'check', 'run' }).Count) {
        throw @{ code = 'UPDATE_BUSY'; message = '這個工具排在安裝或更新清單裡，請等它完成。' }
    }
    if ($script:ToolStarting.ContainsKey($Id)) { throw @{ code = 'ALREADY_STARTING'; message = '這個工具正在啟動，請等它完成。' } }
}

# 主迴圈每一輪呼叫一次：代做背景要求的步驟，並收下結果。每次都很快回來，啟動工具也是分次檢查。
function Step-UpdateJob {
    $j = $script:UpdateJob
    if (-not $j) { return }
    if ($j.State -ne 'running') {
        # Hub 更新完成：等頁面讀到新網址再關閉；頁面已經關掉時最多等 5 秒
        if ($j.Kind -eq 'hub' -and $j.State -eq 'done' -and ($j.Seen -or ((Get-Date) - $j.EndedAt).TotalSeconds -gt 5)) { $script:Shutdown = $true }
        return
    }
    $id = [string]$j.Tool.Id
    if ($j.Link.ask) {
        $answer = @{ value = $null; error = '' }
        try {
            switch ($j.Link.ask) {
                'commit' {
                    if ($j.Link.cancel) { throw '已取消。' }
                    $j.Link.locked = $true
                }
                'status' {
                    if ($script:ToolStarting.ContainsKey($id)) { return }   # 下載期間按了啟動：等它啟動完（最多 30 秒）再看
                    $answer.value = Get-ToolStatus $j.Tool -Strict
                }
                'version' { $answer.value = [string](Get-Tools | Where-Object Id -CEQ $id).Version }
                'busy' {
                    if (-not $j.Ask) { $j.Ask = Request-JobsFresh }
                    if (-not (Test-JobsFresh $j.Ask)) { return }
                    # 工具中途重新啟動過，工作編號可能從頭算，先前的確認就不算數
                    $ok = if ($j.Confirmed -and $j.Confirmed.pid -eq [int](Get-ToolStatus $j.Tool).pid) { $j.Confirmed } elseif ($j.Confirmed) { @{ jobs = @(); unknown = $false } }
                    $answer.value = Get-ToolBusyReason $id $ok
                }
                'stopped' {
                    $script:ToolProcs.Remove($id)
                    Save-KeptTools
                }
                'start' {
                    if (-not $j.Start) { $j.Start = Start-ToolBegin $id }
                    $r = Step-ToolStart $j.Start
                    if ($null -eq $r) { return }
                    $answer.value = $r
                }
            }
        } catch { $answer.error = Get-ErrorMessage $_ }
        $j.Start = $null; $j.Ask = $null
        $j.Link.ask = $null
        $j.Link.answer = $answer
        return
    }
    if (-not $j.Async.IsCompleted) { return }
    try {
        $out = $j.PS.EndInvoke($j.Async)
        if ($j.PS.HadErrors -and $j.PS.Streams.Error.Count -gt 0) { throw $j.PS.Streams.Error[0].Exception }
        $j.Result = @($out) | Select-Object -Last 1
        $j.State = 'done'; $j.Link.stage = 'done'
        $script:ToolStartErrors.Remove($id)   # 換過版本，先前的失敗不算數
    } catch {
        # 取消的要求只在替換檔案之前有效，所以沒有鎖定就停下來的都是取消造成的
        if ($j.Link.cancel -and -not $j.Link.locked) { $j.State = 'canceled' }
        else { $j.Error = Get-ErrorMessage $_; $j.State = 'failed' }
    } finally { $j.PS.Dispose(); $j.EndedAt = Get-Date }
}

function Get-UpdateJobView {
    $j = $script:UpdateJob
    if (-not $j) { return $null }
    if ($j.State -ne 'running') { $j.Seen = $true }
    return [pscustomobject]@{ id = $j.Id; toolId = [string]$j.Tool.Id; name = [string]$j.Tool.Name; kind = $j.Kind; state = $j.State; stage = [string]$j.Link.stage
        received = [long]$j.Link.received; total = [long]$j.Link.total; result = $j.Result; error = $j.Error
        canCancel = ($j.State -eq 'running' -and -not $j.Link.locked -and -not $j.Link.cancel); cancelling = ($j.State -eq 'running' -and [bool]$j.Link.cancel) }
}

# 取消進行中的安裝或更新清單。已經開始替換檔案的那一個會做完，清單裡後面的不再安裝
function Stop-UpdateWork([string]$WorkId) {
    $q = $script:UpdateQueue; $j = $script:UpdateJob
    $inQueue = (Test-UpdateQueueRunning) -and $q.Id -ceq $WorkId
    if (-not $inQueue -and -not ((Test-UpdateRunning) -and $j.Id -ceq $WorkId -and -not (Test-UpdateQueueRunning))) {
        throw @{ code = 'NOT_RUNNING'; message = '這個安裝已經結束。' }
    }
    if (-not $inQueue -and $j.Link.locked) { throw @{ code = 'CANNOT_CANCEL'; message = '正在替換檔案，這一步不能取消，請等它完成。' } }
    if ($inQueue) { $q.Cancel = $true }
    if ((Test-UpdateRunning) -and -not $j.Link.locked) {
        $j.Link.cancel = $true
        try { if ($j.Link.abort) { $j.Link.abort.Cancel() } } catch { }   # 下載已經結束
    }
}

# ---------------- 延後回應 ----------------
# 需要等待的請求（啟動／停止工具、選資料夾、檢查更新）把 $ctx.Deferred 設成
# @{ State; Poll = { param($state, $ctx) ...; 完成時填好 $ctx 並回傳 $true } }，
# 主迴圈每一輪呼叫一次 Poll；完成才送出回應。其他請求照常立即處理。
$script:Pending = New-Object System.Collections.ArrayList

function Set-ErrorJson($ctx, $err) {
    if ($err.TargetObject -is [hashtable] -and $err.TargetObject.ContainsKey('code')) {
        Send-JsonRaw $ctx ([pscustomobject]@{ ok = $false; error = [pscustomobject]$err.TargetObject }) 400
    } else {
        Send-JsonRaw $ctx ([pscustomobject]@{ ok = $false; error = [pscustomobject]@{ code = 'INTERNAL'; message = $err.Exception.Message; detail = $null } }) 500
    }
}

function Step-PendingResponses {
    if ($script:Pending.Count -eq 0) { return }
    foreach ($p in @($script:Pending)) {
        $done = $false
        try { $done = [bool](& $p.Ctx.Deferred.Poll $p.Ctx.Deferred.State $p.Ctx | Select-Object -Last 1) }
        catch { Set-ErrorJson $p.Ctx $_; $done = $true }
        if (-not $done) { continue }
        [void]$script:Pending.Remove($p)
        try { Send-Response $p.H ([int]$p.Ctx.Code) ([string]$p.Ctx.Type) ([byte[]]$p.Ctx.Bytes) }
        catch { try { $p.H.Response.Abort() } catch { } }
    }
}


# 工具頁能不能嵌進 Hub：看工具首頁的 X-Frame-Options 與 CSP frame-ancestors。
# 嵌入被擋時瀏覽器只會顯示一個禁止圖示，Hub 先問過就能顯示原因與替代做法。
function Test-ToolEmbeddable($Response) {
    $hub = "http://127.0.0.1:$Port"
    if (-not $Response) { return @{ embeddable = $true; reason = '' } }   # 讀不到就不阻擋，交給 iframe 自己載入
    $xfo = ''; $csp = ''
    foreach ($h in $Response.Headers) {
        if ($h.Key -eq 'X-Frame-Options') { $xfo = @($h.Value) -join ',' }
        elseif ($h.Key -eq 'Content-Security-Policy') { $csp = @($h.Value) -join ',' }
    }
    if ($xfo -match '(?i)deny|sameorigin') { return @{ embeddable = $false; reason = "工具回應 X-Frame-Options: $xfo，不允許被其他頁面嵌入。" } }
    if ($csp -match '(?i)frame-ancestors\s+([^;]*)') {
        $allowed = @($Matches[1].Trim() -split '\s+')
        $ok = $false
        foreach ($a in $allowed) {
            $a = $a.Trim("'").ToLowerInvariant()
            if ($a -eq '*' -or $a -eq $hub -or $a -eq "http://localhost:$Port" -or $a -eq 'http://127.0.0.1:*' -or $a -eq 'http://localhost:*') { $ok = $true; break }
        }
        if (-not $ok) {
            return @{ embeddable = $false; reason = "工具只允許 $($Matches[1].Trim()) 嵌入，這個 Hub 在 $hub。通常是工具不是由這個 Hub 啟動，或 Hub 換了 port。" }
        }
    }
    return @{ embeddable = $true; reason = '' }
}

# 檢查更新的結果：記下可以安裝的套件（10 分鐘內有效）並回應頁面
function Send-UpdateOffer($ctx, $t, $offer) {
    $update = $null
    if ($offer) {
        $script:ToolUpdateOffers[$t.Id] = @{ offer = $offer; current = $t.Version; expires = (Get-Date).AddMinutes(10) }
        $update = @{ version = $offer.version; notes = $offer.notes; variant = $offer.variant; size = $offer.size; page = $offer.page }
    }
    $message = if (-not $offer -and $t.Source -eq 'catalog' -and $t.Id -in $script:PortablePythonToolIds) {
        '目前沒有相容的安裝套件。輕量版需要 Python 3.11 以上及工具所需的相依套件；也可以等待發布內附 Python 的完整版。'
    }
    Send-JsonRaw $ctx @{ ok = $true; update = $update; message = [string]$message; status = $(if ($update) { 'available' } else { 'latest' })
        current = [string]$t.Version; runFrom = $(if ($t.Id -ceq 'dev-toolbox') { $script:HubRunFrom } else { $null }) }
}

function Route-Request($req, $ctx) {
    $path = ($req.RawUrl -split '\?')[0]
    $method = ([string]$req.Method).ToUpperInvariant()

    if ($method -eq 'GET') {
        switch ($path) {
            '/api/health' {
                Send-JsonRaw $ctx ([pscustomobject]@{
                    ok = $true; id = [string]$script:HubManifest.id; version = [string]$script:HubManifest.version
                    pid = $PID; port = $Port; uptimeSec = [int]((Get-Date) - $script:StartedAt).TotalSeconds
                    # 介面用來判斷伺服器是不是新程式（介面檔更新後、伺服器沒重開時提示）
                    features = @('cleanup', 'hub-update-status', 'update-progress', 'kit-demo', 'keep-tools', 'show-kit', 'app-window', 'auto-start', 'release-notes', 'tool-versions', 'notify', 'tool-log', 'jobs-refresh', 'update-all', 'install-cancel')
                    uiKit = Get-UiKitVersion (Join-Path $script:KitDir 'ui-kit.css')
                    runFrom = $script:HubRunFrom
                    updateStorage = if ($script:ToolUpdateStore -eq $script:HubLibraryStore) { 'local' } else { 'portable' }
                })
                return
            }
            '/api/info' {
                Send-JsonRaw $ctx ([pscustomobject]@{ ok = $true; tool = $script:HubManifest; dataDir = $script:DataDir })
                return
            }
            '/api/tools' {
                # 通知區圖示也會讀這個端點，加 ?page=1 的才是頁面，focus 只給頁面一次
                $focus = ''
                if ($script:FocusTool -and $req.RawUrl -match '[?&]page=1(&|$)') {
                    if (((Get-Date) - $script:FocusTool.At).TotalSeconds -lt 15) { $focus = $script:FocusTool.Id }
                    $script:FocusTool = $null
                }
                Send-ToolsView $ctx @{ ok = $true; focus = $focus }
                return
            }
            '/api/settings' {
                Send-JsonRaw $ctx ([pscustomobject]@{ ok = $true; settings = (Get-SettingsView) })
                return
            }
            '/api/tools/update/progress' {
                Send-JsonRaw $ctx ([pscustomobject]@{ ok = $true; job = (Get-UpdateJobView); queue = (Get-UpdateQueueView) })
                return
            }
            '/api/tools/log' {
                $id = if ($req.RawUrl -match '[?&]id=([^&]*)') { [Uri]::UnescapeDataString($Matches[1]) } else { '' }
                Send-JsonRaw $ctx (Get-ToolLog $id)
                return
            }
            '/api/cleanup/status' {
                Send-JsonRaw $ctx ([pscustomobject]@{ ok = $true; job = (Get-CleanupJobView) })
                return
            }
            '/api/icon' {
                $iconId = ''
                $qs = (([string]$req.RawUrl) -split '\?', 2)
                if ($qs.Count -eq 2) {
                    foreach ($pair in ($qs[1] -split '&')) {
                        $kv = $pair -split '=', 2
                        if ($kv.Count -eq 2 -and $kv[0] -eq 'id') { $iconId = [Uri]::UnescapeDataString($kv[1]) }
                    }
                }
                $f = Get-ToolIconFile $iconId
                if (-not $f) { Send-Text $ctx 404 '404 Not Found'; return }
                $ctx.Code = 200; $ctx.Type = $f.Type; $ctx.Bytes = [IO.File]::ReadAllBytes($f.Path)
                return
            }
            '/api/activity' {
                # $req 只有 RawUrl（見 Read-ClientRequest），query 自己拆
                $lim = 0
                $qs = (([string]$req.RawUrl) -split '\?', 2)
                if ($qs.Count -eq 2) {
                    foreach ($pair in ($qs[1] -split '&')) {
                        $kv = $pair -split '=', 2
                        if ($kv.Count -eq 2 -and $kv[0] -eq 'limit') { [void][int]::TryParse($kv[1], [ref]$lim) }
                    }
                }
                if ($lim -lt 1 -or $lim -gt 100) { $lim = 20 }
                Send-JsonRaw $ctx (Get-Activity $lim)
                return
            }
            '/api/python' {
                # 全域來源（不含各工具 .venv）＋每個 Python 工具實際會用哪一個
                $rows = @(foreach ($c in @(Get-PythonCandidates $null)) {
                    @{ Source = $c; Check = $(if ($c.found) { Start-PythonCheck $c.path } else { @{ Result = @{ ok = $false; version = ''; message = '' } } }) }
                })
                $ctx.Deferred = @{ State = $rows; Poll = {
                    param($rows, $c)
                    if (@($rows | Where-Object { -not $_.Check.Result }).Count) { return $false }
                    $srcList = @(foreach ($r in $rows) {
                        $s = $r.Source; $v = $r.Check.Result
                        [pscustomobject]@{ source = $s.source; label = $s.label; path = $s.path; found = $s.found; version = $v.version; usable = [bool]$v.ok; message = $v.message }
                    })
                    $perTool = @(foreach ($t in @(Get-Tools)) {
                        if (-not $t.Installed -or [string]$t.Manifest.runtime.kind -ne 'python') { continue }
                        $first = @(Get-PythonCandidates $t.Dir | Where-Object { $_.found }) | Select-Object -First 1
                        [pscustomobject]@{ id = $t.Id; name = $t.Name; source = $(if ($first) { $first.source } else { '' }); path = $(if ($first) { $first.path } else { '' }) }
                    })
                    Send-JsonRaw $c ([pscustomobject]@{ ok = $true; sources = $srcList; tools = $perTool })
                    return $true
                } }
                return
            }
            default {
                $f = Get-StaticFile $path
                if ($f) {
                    $ctx.Code = 200; $ctx.Type = $f.Type; $ctx.Bytes = $f.Bytes
                    $ctx.FrameSelf = $path.StartsWith('/kit-demo/')
                    return
                }
                Send-Text $ctx 404 "404 Not Found"
                return
            }
        }
    }

    # POST
    switch ($path) {
        '/api/settings/reset' {
            $b = Read-JsonBody $req
            if ($b.confirm -isnot [bool] -or -not $b.confirm) { throw @{ code = 'BAD_REQUEST'; message = '請先確認重設。' } }
            if ((Test-UpdateRunning) -or (Test-UpdateQueueRunning)) { throw @{ code = 'UPDATE_BUSY'; message = '正在下載或安裝更新，請等它完成再重設。' } }
            if ($script:ToolStarting.Count) { throw @{ code = 'ALREADY_STARTING'; message = '有工具正在啟動，請等它完成再重設。' } }
            if ($script:ToolRemoving.Count) { throw @{ code = 'TOOL_BUSY'; message = '正在刪除工具的檔案，請等它完成再重設。' } }
            # 重設會移除匯入登記：還在執行的匯入工具會從清單消失，之後在 Hub 裡停不掉（和「移除」同樣的限制）
            $busy = @((Get-ToolLibrary).imports | Where-Object { $_ -and $script:ToolProcs.ContainsKey([string]$_.id) -and (Test-ToolAlive ([string]$_.id)) })
            if ($busy.Count) { throw @{ code = 'TOOL_RUNNING'; message = "請先停止匯入的工具再重設：$(@($busy.name) -join '、')。" } }
            Save-ToolLibrary ([pscustomobject]@{ imports = @(); links = @(); hidden = @() })
            Save-HubSettings ([pscustomobject]@{ pythonPath = ''; keepTools = $false; showKit = $false; appWindow = $true })
            Set-AutoStart $false
            $script:ToolUpdateOffers.Clear()
            $script:RuntimeDetailCache.Clear()
            Send-JsonRaw $ctx @{ ok = $true }
            return
        }
        { $_ -in '/api/cleanup/preview', '/api/cleanup/execute' } {
            $running = Get-CleanupJobView
            if ($running -and $running.state -eq 'running') { throw @{ code = 'CLEANUP_BUSY'; message = '清理舊版正在進行中，請等它完成。' } }
            if ($path -eq '/api/cleanup/preview') {
                Start-CleanupJob 'preview' @() $false
            } else {
                $b = Read-JsonBody $req
                if ($b.confirm -isnot [bool] -or -not $b.confirm) { throw @{ code = 'BAD_REQUEST'; message = '請先確認要清理的版本。' } }
                if ($b.permanent -isnot [bool]) { throw @{ code = 'BAD_REQUEST'; message = '缺少刪除方式。' } }
                $items = @()
                foreach ($i in @($b.items)) {
                    if ($i.id -isnot [string] -or -not $script:ToolReleaseRepos.ContainsKey($i.id) -or
                        $i.version -isnot [string] -or -not (ConvertTo-ToolVersion $i.version)) {
                        throw @{ code = 'BAD_REQUEST'; message = '清理清單包含無效的工具或版本。' }
                    }
                    $items += [pscustomobject]@{ id = $i.id; version = $i.version }
                }
                if ($items.Count -eq 0 -or $items.Count -gt 500) { throw @{ code = 'BAD_REQUEST'; message = '沒有要清理的版本。' } }
                Start-CleanupJob 'execute' $items ([bool]$b.permanent)
            }
            Send-JsonRaw $ctx ([pscustomobject]@{ ok = $true; job = (Get-CleanupJobView) })
            return
        }
        '/api/tools/library' {
            try { $removal = Update-ToolLibrary (Read-JsonBody $req) }
            catch { throw @{ code = $(if ($_.TargetObject.code) { $_.TargetObject.code } else { 'LIBRARY_ERROR' }); message = (Get-ErrorMessage $_) } }
            if ($removal) {
                $ctx.Deferred = @{ State = $removal; Poll = {
                    param($s, $c)
                    try { if (-not (Step-ToolRemoval $s)) { return $false } }
                    catch { throw @{ code = 'LIBRARY_ERROR'; message = (Get-ErrorMessage $_) } }
                    Send-JsonRaw $c @{ ok = $true }
                    return $true
                } }
                return
            }
            Send-JsonRaw $ctx @{ ok = $true }
            return
        }
        '/api/tools/folder' {
            $ctx.Deferred = @{ State = (Start-FolderPicker); Poll = {
                param($st, $c)
                $r = Step-FolderPicker $st
                if ($null -eq $r) { return $false }
                Send-JsonRaw $c @{ ok = $true; path = $r.path; cancelled = $r.cancelled }
                return $true
            } }
            return
        }
        '/api/tools/icon/favicon' {
            # 只在使用者按「抓取網站圖示」時才連網；在背景下載，Hub 不會被卡住
            $b = Read-JsonBody $req
            $t = @(Get-Tools | Where-Object { $_.Id -ceq [string]$b.id }) | Select-Object -First 1
            if (-not $t -or $t.Source -ne 'link') { throw @{ code = 'BAD_ARGS'; message = '只有網站連結可以抓取網站圖示。' } }
            $u = [uri](ConvertTo-ToolLink $t.Url)
            $favUrl = "$($u.Scheme)://$($u.Authority)/favicon.ico"
            $ps = [PowerShell]::Create()
            [void]$ps.AddScript({
                param($url, $max)
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
                $rq = [System.Net.HttpWebRequest]::Create($url)
                $rq.Timeout = 6000; $rq.ReadWriteTimeout = 6000; $rq.UserAgent = 'Dev-Toolbox-Hub'
                $resp = $rq.GetResponse()
                try {
                    $s = $resp.GetResponseStream(); $ms = New-Object IO.MemoryStream; $buf = New-Object byte[] 8192
                    while (($n = $s.Read($buf, 0, $buf.Length)) -gt 0) { $ms.Write($buf, 0, $n); if ($ms.Length -gt $max) { throw '網站圖示太大（超過 256 KB）。' } }
                    [Convert]::ToBase64String($ms.ToArray())
                } finally { $resp.Close() }
            }).AddArgument($favUrl).AddArgument($script:IconMaxBytes)
            $job = @{ PS = $ps; Async = $ps.BeginInvoke() }
            $ctx.Deferred = @{ State = @{ Id = $t.Id; Job = $job }; Poll = {
                param($st, $c)
                try { $res = Step-BackgroundRest $st.Job }
                catch {
                    $ex = $_.Exception
                    while ($ex.InnerException) { $ex = $ex.InnerException }
                    throw @{ code = 'FAVICON_FAILED'; message = "抓不到網站圖示（$($ex.Message)）。可以改用「上傳圖片」。" }
                }
                if ($null -eq $res) { return $false }
                $bytes = [Convert]::FromBase64String([string]($res.Data | Select-Object -Last 1))
                try { [void](Save-ToolIconImage $st.Id $bytes) } catch { throw @{ code = 'FAVICON_BAD'; message = "抓到的網站圖示不能用：$($_.Exception.Message)" } }
                $lib = Get-ToolLibrary
                Set-ToolIcon $lib $st.Id 'image' ''
                Save-ToolLibrary $lib
                Send-JsonRaw $c @{ ok = $true }
                return $true
            } }
            return
        }
        '/api/tools/embed-check' {
            $b = Read-JsonBody $req
            $t = @(Get-Tools | Where-Object { $_.Id -eq [string]$b.id }) | Select-Object -First 1
            if (-not $t) { throw @{ code = 'TOOL_NOT_FOUND'; message = '找不到工具' } }
            $st = Get-ToolStatus $t
            if (-not $st) { throw @{ code = 'NOT_RUNNING'; message = '工具沒有在執行' } }
            $ctx.Deferred = @{ State = (Start-ToolRequest "$($st.url)/" 'GET' 1500 -HeadersOnly); Poll = {
                param($s, $c)
                $answer = Step-ToolRequest $s
                if ($null -eq $answer) { return $false }
                try { $r = Test-ToolEmbeddable $answer.response } finally { if ($answer.response) { $answer.response.Dispose() } }
                Send-JsonRaw $c @{ ok = $true; embeddable = $r.embeddable; reason = $r.reason }
                return $true
            } }
            return
        }
        '/api/tools/folder/cancel' {
            Stop-FolderPicker
            Send-JsonRaw $ctx @{ ok = $true }
            return
        }
        '/api/tools/update/check' {
            $b = Read-JsonBody $req
            $t = Get-UpdatableTool ([string]$b.id)
            # list：只要各版的更新說明，不挑安裝套件，也不影響已經查好的更新
            $list = $b.list -is [bool] -and $b.list
            if (-not $list) { $script:ToolUpdateOffers.Remove($t.Id) }
            $repo = $script:ToolReleaseRepos[$t.Id]
            if (-not $repo) { throw '這個工具沒有設定公開更新來源。' }
            # GitHub 查詢在背景 runspace 跑（最多 12 秒），Hub 在等的時候照常回應其他請求。
            # 同一個 repo 一小時內直接用快取（按「檢查更新」force 時才提早重查）；次數用完時在恢復前都不查。
            $cache = $script:ReleaseCache[$repo]
            $force = $b.force -is [bool] -and $b.force
            $manifest = if ($cache -and $list) { 'ready' } elseif ($cache) { Get-ReleaseManifestState $cache $repo $t.Id ([string]$t.Version) } else { 'missing' }
            $age = if ($cache) { ((Get-Date) - $cache.At).TotalSeconds } else { -1 }
            $maxAge = if ($manifest -eq 'missing') { 0 } elseif ($force) { $script:ReleaseForceSeconds }
                elseif ($manifest -eq 'fail') { 300 } else { $script:ReleaseCacheMinutes * 60 }
            $fresh = $cache -and $age -ge 0 -and $age -lt $maxAge
            if ($script:GitHubBlockedUntil -and (Get-Date) -ge $script:GitHubBlockedUntil) { $script:GitHubBlockedUntil = $null }
            $blocked = -not $fresh -and $null -ne $script:GitHubBlockedUntil
            # manifest 不齊時不帶 ETag：304 不會附清單，也就不會再抓 manifest
            $job = if ($fresh -or $blocked) { $null } else { Start-ReleaseQuery "https://api.github.com/repos/$repo/releases?per_page=100" $(if ($manifest -eq 'ready') { $cache.ETag } else { '' }) 12 $t.Id ([string]$t.Version) $repo }
            $ctx.Deferred = @{ State = @{ Tool = $t; Repo = $repo; Job = $job; List = $list; Select = $null }; Poll = {
                param($st, $c)
                if ($st.Select) {
                    $res = Step-HubTask $st.Select
                    if ($null -eq $res) { return $false }
                    Send-UpdateOffer $c $st.Tool ($res.Data | Select-Object -Last 1)
                    return $true
                }
                # status：available（有新版）／latest（已是最新）／error（連不到 GitHub 等）；
                # 連線失敗也回 ok:true，讓介面分得出「已是最新」和「查不到」（舊欄位 update、message 不變）
                $sendError = {
                    param($msg)
                    Send-JsonRaw $c @{ ok = $true; update = $null; status = 'error'; message = $msg
                        current = [string]$st.Tool.Version; runFrom = $(if ($st.Tool.Id -ceq 'dev-toolbox') { $script:HubRunFrom } else { $null }) }
                }
                $cache = $script:ReleaseCache[$st.Repo]
                if ($st.Job) {
                    try { $res = Step-BackgroundRest $st.Job }
                    catch {
                        $ex = $_.Exception; while ($ex.InnerException) { $ex = $ex.InnerException }
                        & $sendError "無法連到 GitHub：$($ex.Message)"
                        return $true
                    }
                    if ($null -eq $res) { return $false }
                    $r = $res.Data | Select-Object -Last 1
                    if ($r.notModified -and $cache) { $cache.At = Get-Date; $releases = $cache.Releases; Save-ReleaseCache }
                    elseif ($r.httpError) {
                        $limited = $r.httpError -in 403, 429 -and $r.remaining -eq '0'
                        if ($limited) {
                            $script:GitHubBlockedUntil = try { [DateTimeOffset]::FromUnixTimeSeconds([long]$r.reset).LocalDateTime } catch { (Get-Date).AddMinutes(10) }
                        }
                        if ($cache) { $releases = $cache.Releases }   # 被限制或 GitHub 暫時錯誤：沿用上次查到的資料
                        elseif ($limited) { & $sendError (Get-GitHubLimitMessage); return $true }
                        else { & $sendError "GitHub 回應 HTTP $($r.httpError)，請稍後再試。"; return $true }
                    } else {
                        $releases = @(Select-ReleaseFields $r.releases)
                        $script:ReleaseCache[$st.Repo] = @{ ETag = [string]$r.etag; Releases = $releases; At = Get-Date }
                        if ($r.manifests) { foreach ($k in @($r.manifests.Keys)) { $script:ToolManifestCache[$k] = $r.manifests[$k] } }
                        Save-ReleaseCache
                    }
                } elseif ($cache) { $releases = $cache.Releases }
                else { & $sendError (Get-GitHubLimitMessage); return $true }
                $t = $st.Tool
                $store = if ($t.Source -eq 'import') { Get-ImportedToolStore $t.ImportPath $t.Id } else { $ToolUpdateStore }
                if ($st.List) {
                    $rows = @(Get-ReleaseHistory $releases)
                    if ($t.Id -cne 'dev-toolbox') {
                        $toolStore = Join-Path $store $t.Id
                        foreach ($row in $rows) {
                            $rel = @($releases | Where-Object { $_.tag_name -ceq "v$($row.version)" })[0]
                            $row | Add-Member -NotePropertyName installable -NotePropertyValue ([bool](Test-ReleasePackage $rel $t.Id $row.version))
                            $row | Add-Member -NotePropertyName stored -NotePropertyValue ([bool]($t.Installed -and (Test-StoredToolVersion $toolStore $t.Id $row.version)))
                            $row | Add-Member -NotePropertyName blocked -NotePropertyValue (Get-ToolVersionBlock $t $row.version)
                        }
                    }
                    Send-JsonRaw $c @{ ok = $true; status = 'list'; releases = $rows }
                    return $true
                }
                $st.Select = Start-ReleaseSelect $t $st.Repo $releases $store
                return $false
            } }
            return
        }
        '/api/tools/update/pick' {
            # 選定一個版本：回傳套件資訊給確認視窗，之後用 apply 帶 pick 安裝。
            # stored 表示本機已有（或是資料夾內附的版本），切換時不用下載。
            $b = Read-JsonBody $req
            $t = Get-UpdatableTool ([string]$b.id)
            if ($t.Id -ceq 'dev-toolbox') { throw 'Hub 本身不提供選版本安裝。' }
            $script:ToolPickOffers.Remove($t.Id)
            $text = [string]$b.version
            $version = ConvertTo-ToolVersion $text
            if (-not $version) { throw '版本號不正確。' }
            if ($text -ceq $t.Version) { throw '目前就是這個版本。' }
            $blocked = Get-ToolVersionBlock $t $text
            if ($blocked) { throw @{ code = 'VERSION_BLOCKED'; message = $blocked } }
            $repo = $script:ToolReleaseRepos[$t.Id]
            $cache = $script:ReleaseCache[$repo]
            $history = if ($cache) { @(Get-ReleaseHistory $cache.Releases) } else { @() }
            $row = @($history | Where-Object { $_.version -ceq $text })[0]
            $store = if ($t.Installed) { $t.Store } else { $ToolUpdateStore }
            $bundled = $t.Installed -and $text -ceq $t.BundledVersion
            # 不是最新版（或比內附版舊）就停在這一版，不再提醒更新；改回內附版不用停
            $hold = -not $bundled -and (-not $history.Count -or $version -lt [version]$history[0].version -or
                ($t.BundledVersion -and $version -lt (ConvertTo-ToolVersion $t.BundledVersion)))
            $save = {
                param($offer, $tool, $hold)
                foreach ($p in @{ pick = $true; hold = [bool]$hold }.GetEnumerator()) { $offer | Add-Member -NotePropertyName $p.Key -NotePropertyValue $p.Value -Force }
                $script:ToolPickOffers[$tool.Id] = @{ offer = $offer; current = $tool.Version; expires = (Get-Date).AddMinutes(10) }
                @{ version = $offer.version; variant = $offer.variant; size = $offer.size; page = $offer.page
                    stored = [bool]$offer.stored; bundled = [bool]$offer.bundled; hold = [bool]$hold }
            }
            if ($bundled -or ($t.Installed -and (Test-StoredToolVersion (Join-Path $store $t.Id) $t.Id $text))) {
                $offer = [pscustomobject]@{ version = $text; variant = ''; size = 0; page = [string]$row.page; stored = $true; bundled = [bool]$bundled }
                Send-JsonRaw $ctx @{ ok = $true; offer = (& $save $offer $t $hold) }
                return
            }
            if (-not $row) { throw '找不到這個版本，請重新打開版本清單。' }
            $release = @($cache.Releases | Where-Object { $_.tag_name -ceq "v$text" })[0]
            $name = "$($t.Id)-$text.update.json"
            $url = "https://github.com/$repo/releases/download/v$text/$name"
            $asset = @($release.assets | Where-Object { $_.name -ceq $name -and $_.state -eq 'uploaded' })
            $job = if ($asset.Count -eq 1 -and $script:ToolManifestCache[$url] -isnot [pscustomobject]) { Start-ManifestFetch $asset[0] $url }
            $ctx.Deferred = @{ State = @{ Tool = $t; Repo = $repo; Release = $release; Url = $url; Job = $job; Store = $store; Hold = $hold; Save = $save; Select = $null }; Poll = {
                param($st, $c)
                if ($st.Select) {
                    $res = Step-HubTask $st.Select
                    if ($null -eq $res) { return $false }
                    $offer = $res.Data | Select-Object -Last 1
                    if (-not $offer) { throw '這個版本沒有能在這台電腦安裝的套件。' }
                    Send-JsonRaw $c @{ ok = $true; offer = (& $st.Save $offer $st.Tool $st.Hold) }
                    return $true
                }
                if ($st.Job) {
                    $res = Step-BackgroundRest $st.Job
                    if ($null -eq $res) { return $false }
                    $m = ($res.Data | Select-Object -Last 1).manifest
                    if ($m -isnot [pscustomobject]) { throw '下載這個版本的安裝資訊失敗，請稍後再試。' }
                    $script:ToolManifestCache[$st.Url] = $m
                    Save-ReleaseCache
                }
                # 挑套件的規則和更新相同，只是把目前版本當成 0.0.0，而且只給選定的這一個 Release
                $probe = $st.Tool.PSObject.Copy()
                if ($probe.Version) { $probe.Version = '0.0.0' }
                $st.Select = Start-ReleaseSelect $probe $st.Repo @($st.Release) $st.Store
                return $false
            } }
            return
        }
        '/api/tools/update/apply' {
            $b = Read-JsonBody $req
            if ((Test-UpdateRunning) -or (Test-UpdateQueueRunning)) { throw @{ code = 'UPDATE_BUSY'; message = '另一個安裝或更新正在進行中，請等它完成。' } }
            $t = Get-UpdatableTool ([string]$b.id)
            $offers = if ($b.pick -is [bool] -and $b.pick) { $script:ToolPickOffers } else { $script:ToolUpdateOffers }
            $checked = $offers[$t.Id]
            if (-not $checked -or $checked.current -cne $t.Version -or
                $checked.offer.version -cne [string]$b.version -or $checked.expires -lt (Get-Date)) {
                throw @{ code = 'UPDATE_EXPIRED'; message = '請重新檢查更新後再安裝。' }
            }
            $kind = if ($t.Id -eq 'dev-toolbox') { 'hub' } elseif ($t.Source -eq 'catalog') { 'catalog' } else { 'tool' }
            $restart = $b.restart -is [bool] -and $b.restart
            if ($kind -eq 'hub' -and -not $restart) { throw '請確認重新啟動 Hub。' }
            if ($kind -eq 'tool') {
                if ($script:ToolStarting.ContainsKey($t.Id)) { throw @{ code = 'ALREADY_STARTING'; message = '工具正在啟動，請等它啟動完成再更新。' } }
                $running = Get-ToolStatus $t -Strict
                if ($running -and -not $running.managed) { throw '請先關閉在 Hub 外啟動的工具，再重新更新。' }
                if ($running -and -not $restart) { throw '工具已開始執行，請重新檢查更新並確認重新啟動。' }
            }
            $offers.Remove($t.Id)
            # 頁面傳來確認視窗列出的工作；停止前重查時，只有這些可以中斷
            $confirmed = @{ jobs = @($b.jobs | Where-Object { $_ } | ForEach-Object { [string]$_ }); unknown = ($b.jobsUnknown -is [bool] -and $b.jobsUnknown); pid = $(if ($kind -eq 'tool' -and $running) { [int]$running.pid } else { 0 }) }
            Start-UpdateJob $t $checked.offer $kind $restart -Confirmed $confirmed
            Send-JsonRaw $ctx ([pscustomobject]@{ ok = $true; job = (Get-UpdateJobView) })
            return
        }
        '/api/tools/update/cancel' {
            Stop-UpdateWork ([string](Read-JsonBody $req).work)
            Send-JsonRaw $ctx ([pscustomobject]@{ ok = $true; job = (Get-UpdateJobView); queue = (Get-UpdateQueueView) })
            return
        }
        '/api/tools/update/all' {
            if ((Test-UpdateRunning) -or (Test-UpdateQueueRunning)) { throw @{ code = 'UPDATE_BUSY'; message = '另一個安裝或更新正在進行中，請等它完成。' } }
            Start-UpdateQueue (Read-JsonBody $req).items
            Send-JsonRaw $ctx ([pscustomobject]@{ ok = $true; queue = (Get-UpdateQueueView) })
            return
        }
        '/api/tools/start' {
            $b = Read-JsonBody $req
            $id = [string]$b.id
            if (-not $id) { throw @{ code = 'BAD_ARGS'; message = '缺少 id' } }
            Assert-ToolNotSwitching $id
            try { $st = Start-ToolBegin $id }
            catch {
                # 例如找不到 Python、執行檔打不開；「已在執行」之類的不算啟動失敗
                if ($_.TargetObject.code -notin 'ALREADY_RUNNING', 'ALREADY_STARTING', 'TOOL_NOT_FOUND', 'BAD_ARGS') { Add-ToolStartError $id $_ $false }
                throw
            }
            if ($st.Done) { Send-JsonRaw $ctx ([pscustomobject]@{ ok = $true; result = $st.Result }); return }
            $ctx.Deferred = @{ State = $st; Poll = {
                param($s, $c)
                $r = Step-ToolStart $s
                if ($null -eq $r) { return $false }
                Send-JsonRaw $c ([pscustomobject]@{ ok = $true; result = $r })
                return $true
            } }
            return
        }
        '/api/tools/jobs/refresh' {
            # 停止、更新、關閉之前用：立刻重查進行中的工作，查完才回應
            $ctx.Deferred = @{ State = (Request-JobsFresh); Poll = {
                param($s, $c)
                if (-not (Test-JobsFresh $s)) { return $false }
                $c.Deferred = $null
                Send-ToolsView $c @{ ok = $true }
                return (-not $c.Deferred)   # 還要問在 Hub 外執行的工具時，下一輪改等它們
            } }
            return
        }
        '/api/tools/stop' {
            $b = Read-JsonBody $req
            $id = [string]$b.id
            if (-not $id) { throw @{ code = 'BAD_ARGS'; message = '缺少 id' } }
            Assert-ToolNotSwitching $id
            $ctx.Deferred = @{ State = (Stop-ToolBegin $id); Poll = {
                param($s, $c)
                $r = Step-ToolStop $s
                if ($null -eq $r) { return $false }
                Send-JsonRaw $c ([pscustomobject]@{ ok = $true; result = $r })
                return $true
            } }
            return
        }
        '/api/settings' {
            $b = Read-JsonBody $req
            $pp = ([string]$b.pythonPath).Trim().Trim('"')
            if (-not $pp) {
                Update-HubSettings $b
                Send-JsonRaw $ctx ([pscustomobject]@{ ok = $true; settings = (Get-SettingsView) })
                return
            }
            $ctx.Deferred = @{ State = @{ Body = $b; Check = (Start-PythonCheck $pp -Fresh) }; Poll = {
                param($s, $c)
                $v = $s.Check.Result
                if (-not $v) { return $false }
                if (-not $v.ok) { throw @{ code = 'BAD_PYTHON'; message = "這個 Python 不能用：$($v.message)" } }
                Update-HubSettings $s.Body
                Send-JsonRaw $c ([pscustomobject]@{ ok = $true; settings = (Get-SettingsView) })
                return $true
            } }
            return
        }
        '/api/python/check' {
            $b = Read-JsonBody $req
            $pp = ([string]$b.path).Trim().Trim('"')
            if (-not $pp) { throw @{ code = 'BAD_ARGS'; message = '缺少 path' } }
            $ctx.Deferred = @{ State = @{ Path = $pp; Check = (Start-PythonCheck $pp -Fresh) }; Poll = {
                param($s, $c)
                $v = $s.Check.Result
                if (-not $v) { return $false }
                Send-JsonRaw $c ([pscustomobject]@{ ok = $true; result = [pscustomobject]@{ path = $s.Path; usable = [bool]$v.ok; version = $v.version; message = $v.message } })
                return $true
            } }
            return
        }
        '/api/focus' {
            # 通知區圖示：點了某個工具的通知，請開著的頁面切到它（頁面下次輪詢時讀到）
            $id = [string](Read-JsonBody $req).tool
            if ($id -cnotmatch '^[a-z0-9]+(-[a-z0-9]+)*$') { throw @{ code = 'BAD_ARGS'; message = '工具 ID 不正確' } }
            $script:FocusTool = @{ Id = $id; At = Get-Date }
            Send-JsonRaw $ctx @{ ok = $true }
            return
        }
        '/api/shutdown' {
            # 切換版本做到一半不能關，否則工具可能停在未完成的狀態；下載中可以關
            if ((Test-UpdateRunning) -and $script:UpdateJob.Link.stage -eq 'install') { throw @{ code = 'UPDATE_BUSY'; message = "正在安裝或切換 $($script:UpdateJob.Tool.Name) 的版本，完成後再關閉 Hub。" } }
            $script:Shutdown = $true
            Send-JsonRaw $ctx ([pscustomobject]@{ ok = $true; result = [pscustomobject]@{ closing = $true } })
            return
        }
        default {
            Send-Text $ctx 404 "404 Not Found"
            return
        }
    }
}


function Handle-Client($hctx) {
    $ctx = $null
    try {
        $req = Read-ClientRequest $hctx
        $ctx = @{ Code = 200; Type = 'text/plain; charset=utf-8'; Bytes = $null }
        $deny = Test-RequestAllowed $req
        if (-not $deny -and $req.Method -eq 'POST') {
            $req.Body = Read-RequestBody $hctx.Request
            if ($req.Body.Length -gt $script:MaxBodyChars) { $deny = @{ Status = 413; Code = 'PAYLOAD_TOO_LARGE'; Message = '請求內容超過 1 MB' } }
        }
        try {
            if ($deny) {
                if ($deny.Allow) { $hctx.Response.Headers.Add('Allow', [string]$deny.Allow) }
                Send-JsonRaw $ctx ([pscustomobject]@{ ok = $false; error = [pscustomobject]@{ code = $deny.Code; message = $deny.Message; detail = $null } }) ([int]$deny.Status)
            } else {
                Route-Request $req $ctx
            }
        } catch {
            $ctx.Deferred = $null
            Set-ErrorJson $ctx $_
        }
        if ($ctx.Deferred) { [void]$script:Pending.Add(@{ H = $hctx; Ctx = $ctx }); return }
        Send-Response $hctx ([int]$ctx.Code) ([string]$ctx.Type) ([byte[]]$ctx.Bytes) ([bool]$ctx.FrameSelf)
    } catch {
        # 客戶端中斷之類，忽略
        try { $hctx.Response.Abort() } catch { }
    }
}


# 上次留著執行的工具只允許當時的 Hub 網址嵌入，所以先試同一個 port（8700 被 Windows 保留時每次都會換 port）
$keptTools = @(Get-KeptTools)
$keptPort = 0
foreach ($k in $keptTools) { if ($k.Origin -match '^http://127\.0\.0\.1:(\d+)$') { $keptPort = [int]$Matches[1]; break } }

# ---------------- 單實例偵測 ----------------
# 同機重複啟動時不默默開第二個 Hub：先看範圍內是否已有 Hub 在聽（用 /api/health 認 id，
# 不受 Windows 保留 port 影響），有就開瀏覽器連舊實例並結束。-Force 跳過（除錯用）。
if (-not $Force) {
    $scanPorts = if ($script:PortExplicit) { @($Port) } else { @(@($keptPort) + @($Port..($Port + 20)) | Where-Object { $_ -gt 0 } | Select-Object -Unique) }
    foreach ($sp in $scanPorts) {
        if (Test-PortFree $sp) { continue }
        $hb = Invoke-ToolHttp "http://127.0.0.1:$sp/api/health" 'GET' 400
        if ($hb -and $hb.ok -and [string]$hb.id -eq [string]$script:HubManifest.id) {
            $existUrl = "http://127.0.0.1:$sp"
            Write-Host "偵測到 Hub 已在執行：$existUrl（pid $($hb.pid)，版本 $($hb.version)）" -ForegroundColor Yellow
            if ([string]$hb.version -ne [string]$script:HubManifest.version) {
                Write-Host "  舊實例版本（$($hb.version)）與這次要啟動的（$($script:HubManifest.version)）不同；要升級請先停止舊 Hub 視窗。" -ForegroundColor Gray
            }
            Write-Host '已改為開啟既有 Hub，不重複啟動。除錯時要硬開第二實例請加 -Force。' -ForegroundColor Gray
            Open-HubWindow $existUrl ((Get-HubSettings).appWindow)
            exit 0
        }
    }
}

# ---------------- 接手舊 Hub 的 port（更新 Hub 時） ----------------
# 網址不變，瀏覽器記住的外觀、開著的頁面和繼續執行的工具才不會受影響。
# 舊 Hub 放開 port 之後，把同一個監聽器改到原本的網址；60 秒內接不到就留在目前的 port。
function Write-HubRunFile {
    try {
        [IO.File]::WriteAllText($script:RunFile, (ConvertTo-Json ([ordered]@{ url = "http://127.0.0.1:$Port"; pid = $PID; version = [string]$script:HubManifest.version })), (New-Object Text.UTF8Encoding($false)))
    } catch { Write-Host "無法寫入 $($script:RunFile)：$($_.Exception.Message)" -ForegroundColor Yellow }
}

function Step-PortTakeOver {
    $t = $script:TakeOver
    if (-not $t -or (Get-Date) -lt $t.Next) { return }
    if ((Get-Date) -gt $t.Deadline) { $script:TakeOver = $null; return }
    $t.Next = (Get-Date).AddMilliseconds(200)
    if (-not (Test-PortFree $t.Port)) { return }
    $added = @()
    try {
        foreach ($name in '127.0.0.1', 'localhost') {
            $prefix = "http://${name}:$($t.Port)/"
            $listener.Prefixes.Add($prefix)
            $added += $prefix
        }
    } catch {
        foreach ($prefix in $added) { try { [void]$listener.Prefixes.Remove($prefix) } catch { } }
        return   # 舊 Hub 還沒放開，下一輪再試
    }
    foreach ($name in '127.0.0.1', 'localhost') { try { [void]$listener.Prefixes.Remove("http://${name}:$Port/") } catch { } }
    $script:Port = $t.Port
    $script:TakeOver = $null
    Write-HubRunFile
    # 開著的獨立視窗會接著顯示這個 Hub，讓通知區圖示知道不用再開一個
    $windowFile = Join-Path $script:DataDir 'hub-window.txt'
    try {
        if ([IO.File]::ReadAllText($windowFile) -ceq $t.WindowKey) { [IO.File]::WriteAllText($windowFile, "$PID http://127.0.0.1:$($script:Port)") }
    } catch { }
    Write-Host "已接手原本的網址：http://127.0.0.1:$($script:Port)" -ForegroundColor Green
}

# ---------------- 主迴圈 ----------------
$listener = $null
$lastErr = $null
$portDenied = 0; $portInUse = 0
# 明確指定 -Port 時只試那一個；否則從預設 port 往上找（最多 +20），都不行就請系統配一個空的 port。
# 0 代表「向系統要一個」：HttpListener 不能直接綁 0，先用 TcpListener 問到 port 再交給 HttpListener。
$tryPorts = if ($script:PortExplicit) { @($Port) } else { @(@($keptPort) + @($Port..($Port + 20)) | Where-Object { $_ -gt 0 } | Select-Object -Unique) + @(0, 0, 0) }
foreach ($p in $tryPorts) {
    if ($p -eq 0) {
        try {
            $probe = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
            $probe.Start(); $p = ([System.Net.IPEndPoint]$probe.LocalEndpoint).Port; $probe.Stop()
        } catch { $lastErr = $_.Exception.Message; continue }
    }
    $h = New-Object System.Net.HttpListener
    $h.Prefixes.Add("http://127.0.0.1:$p/")
    $h.Prefixes.Add("http://localhost:$p/")
    try {
        $h.Start(); $listener = $h; $Port = $p
        break
    } catch {
        $lastErr = $_.Exception.Message
        $ex = $_.Exception
        while ($ex -and -not ($ex -is [System.Net.HttpListenerException])) { $ex = $ex.InnerException }
        if ($ex) { switch ([int]$ex.ErrorCode) { 5 { $portDenied++ } 32 { $portInUse++ } 183 { $portInUse++ } } }
        try { $h.Close() } catch { }
    }
}
if (-not $listener) {
    $why = if ($portDenied -gt 0 -and $portInUse -eq 0) { '存取被拒（port 被 Windows 保留，或缺少權限）。可用 netsh interface ipv4 show excludedportrange protocol=tcp 查看' } elseif ($portInUse -gt 0 -and $portDenied -eq 0) { 'port 已被其他程式佔用' } else { $lastErr }
    Write-Host "無法監聽 127.0.0.1:$($tryPorts[0])：$why" -ForegroundColor Red
    if ($script:PortExplicit) { Write-Host '不指定 -Port 時會自動找可用的 port。' -ForegroundColor Gray }
    exit 5
}
$interrupted = Restore-InterruptedTools
foreach ($k in $keptTools) {
    try { $null = $k.Proc.Handle } catch { }   # 結束後才讀得到 ExitCode
    $script:ToolProcs[$k.Id] = @{ Proc = $k.Proc; Port = $k.Port; Url = "http://127.0.0.1:$($k.Port)"; OutFile = $k.OutFile; ErrFile = $k.ErrFile
        StartedAt = $k.Proc.StartTime; Keep = $true; Origin = $k.Origin }
}
# 給通知區圖示（Hub-Tray.ps1）找到執行中的 Hub；正常關閉時刪除，留著就代表 Hub 是意外結束。
$script:RunFile = Join-Path $script:DataDir 'hub.json'
$script:TakeOver = $null
if ($TakeOverPort -gt 0 -and $TakeOverPort -ne $Port) {
    $windowKey = ''
    try { $old = Read-JsonFile $script:RunFile; $windowKey = "$($old.pid) $($old.url)" } catch { }
    $script:TakeOver = @{ Port = $TakeOverPort; Deadline = (Get-Date).AddSeconds(60); Next = [datetime]::MinValue; WindowKey = $windowKey }
}
Write-HubRunFile
[Console]::Out.WriteLine("READY http://127.0.0.1:$Port")
[Console]::Out.Flush()
# READY 必須是第一行：更新 Hub 時，舊 Hub 只看第一行來判斷新 Hub 有沒有啟動成功
foreach ($note in $interrupted.notes) { Write-Host $note -ForegroundColor Yellow }
$finalPort = if ($script:TakeOver) { $TakeOverPort } else { $Port }
foreach ($k in $keptTools) {
    Write-Host "接回仍在執行的工具：$($k.Id)（port $($k.Port)）" -ForegroundColor Gray
    if ($k.Origin -cne "http://127.0.0.1:$finalPort") { Write-Host "  Hub 的網址和當時不同，$($k.Id) 要停止再啟動一次，畫面才能嵌在 Hub 裡。" -ForegroundColor Yellow }
}

$url = "http://127.0.0.1:$Port"
Write-Host '===============================================' -ForegroundColor Cyan
Write-Host " Dev-Toolbox Hub 已啟動： $url" -ForegroundColor Green
Write-Host ' 只綁定本機 127.0.0.1；停止請按 Ctrl+C 或關閉此視窗' -ForegroundColor Gray
Write-Host '===============================================' -ForegroundColor Cyan
if ($OpenBrowser) { Open-HubWindow $url ((Get-HubSettings).appWindow) }

# 離開前收掉 Hub spawn 的工具服務（工具另有 -ParentPid 自主退出，這裡雙保險）；
# 設定「關閉 Hub 後工具繼續執行」時留著不動
$pendingCtx = $null
Start-JobWatch
if ($interrupted.folders.Count -or $interrupted.files.Count) {
    [void](Start-HubTask {
        param($folders, $files)
        foreach ($f in $folders) { try { [IO.Directory]::Delete($f, $true) } catch { } }
        foreach ($f in $files) { try { [IO.File]::Delete($f) } catch { } }
    } @($interrupted.folders, $interrupted.files))
}
try {
    while (-not $script:Shutdown) {
        if (-not $pendingCtx) { $pendingCtx = $listener.BeginGetContext($null, $null) }
        # 每 60ms 醒來一次，Ctrl+C 才能及時生效
        if ($pendingCtx.AsyncWaitHandle.WaitOne(60)) {
            $hctx = $null
            try { $hctx = $listener.EndGetContext($pendingCtx) } catch { }
            $pendingCtx = $null
            if ($hctx) { Handle-Client $hctx }
        }
        Step-PendingResponses
        Step-SendingResponses
        Step-UpdateJob
        Step-UpdateQueue
        Step-PortTakeOver
        Step-ToolWatch
        Step-PythonChecks
    }
} finally {
    $script:JobWatch.Data.stop = $true
    Stop-FolderPicker
    if (Test-UpdateRunning) {
        try { $script:UpdateJob.PS.Stop() } catch { }
        Remove-Item -LiteralPath $script:UpdateJob.Path -Force -ErrorAction SilentlyContinue
    }
    foreach ($p in @($script:Pending)) { try { $p.H.Response.Abort() } catch { } }
    # 監聽器一停，還沒送完的回應就會被切斷（包括「關閉 Hub」自己的回應）；已經斷線的不會有結果，所以最多等 3 秒
    $drain = (Get-Date).AddSeconds(3)
    while ($script:Sending.Count -and (Get-Date) -lt $drain) { Step-SendingResponses; Start-Sleep -Milliseconds 20 }
    try { $listener.Stop(); $listener.Close() } catch { }
    $keepOnExit = [bool](Get-HubSettings).keepTools
    foreach ($id in @($script:ToolProcs.Keys)) {
        if ($keepOnExit -and $script:ToolProcs[$id].Keep) { continue }
        try { & taskkill.exe /T /F /PID $script:ToolProcs[$id].Proc.Id 2>&1 | Out-Null } catch {}
    }
    if ($script:Shutdown) {
        # 更新 Hub 時新的 Hub 已經寫入自己的資料，不能刪掉
        try { if ((Read-JsonFile $script:RunFile).pid -eq $PID) { [IO.File]::Delete($script:RunFile) } } catch { }
    }
    Write-Host '已停止監聽。'
}
