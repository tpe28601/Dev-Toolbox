# Dev-Toolbox Hub - 通知區圖示：在背景啟動 Hub-Web.ps1，並提供開啟、關閉與意外結束時的提醒。
# 由 hub.ps1 web 以隱藏視窗啟動。和 Hub 分開執行，選單開著時不會卡住 Hub。
# 結束代碼：0 正常、3 Hub 啟動失敗（已顯示訊息）、其他：圖示本身無法使用（hub.ps1 會改用前景執行）。
param(
    [string]$InstallationRoot,
    [string]$DataDir,
    [switch]$NoWindow,
    [string]$ReadyEvent      # 圖示出現後設定這個事件，hub.ps1 就能關掉啟動視窗
)

$ErrorActionPreference = 'Stop'
if (-not $InstallationRoot) { $InstallationRoot = Split-Path $PSScriptRoot -Parent }
$script:HasDataDir = [bool]$DataDir
if (-not $DataDir) {
    $base = if ($env:DEVTOOLBOX_DATA) { $env:DEVTOOLBOX_DATA } elseif ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'DevToolbox' } else { Join-Path $env:TEMP 'DevToolbox' }
    $DataDir = Join-Path $base 'dev-toolbox-hub'
}
. (Join-Path $PSScriptRoot 'Hub-Window.ps1')
$script:RunFile = Join-Path $DataDir 'hub.json'
$script:WindowFile = Join-Path $DataDir 'hub-window.txt'   # 已經為哪一個 Hub 行程開過獨立視窗
$script:JobsDir = Join-Path $DataDir 'jobs'
$script:EventsFile = Join-Path $DataDir 'hub-events.json'   # 要顯示的通知
[void][IO.Directory]::CreateDirectory($script:JobsDir)

# ---------------- 和 Hub 溝通 ----------------
function Invoke-HubApi([string]$Url, [string]$Path, [string]$Method = 'GET', $Body = @{}, [int]$TimeoutMs = 3000) {
    # 失敗回 $null，不擲例外
    try {
        $req = [Net.HttpWebRequest]::Create("$Url$Path")
        $req.Method = $Method; $req.Timeout = $TimeoutMs; $req.ReadWriteTimeout = $TimeoutMs; $req.Proxy = $null
        if ($Method -eq 'POST') {
            $req.ContentType = 'application/json'
            $req.Headers.Add('X-Toolbox-Request', '1')
            $bytes = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $Body -Compress))
            $req.ContentLength = $bytes.Length
            $s = $req.GetRequestStream(); $s.Write($bytes, 0, $bytes.Length); $s.Close()
        }
        $resp = $req.GetResponse()
        try { return ((New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json) }
        finally { $resp.Close() }
    } catch {
        # Hub 有回應但拒絕（例如正在安裝）：把它的說明帶回去
        $r = $_.Exception.GetBaseException().Response
        if ($r) { try { return ((New-Object IO.StreamReader($r.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json) } catch { } }
        return $null
    }
}

# hub.json：Hub 可以用時寫入、正常關閉時刪除。更新 Hub 時新的 Hub 會改寫它，所以每次都重讀。
# 回傳 Running（在執行）、Crashed（檔案還在但行程不在）、Closed（沒有檔案）
function Get-HubState {
    if (-not [IO.File]::Exists($script:RunFile)) { return @{ State = 'Closed' } }
    try { $j = [IO.File]::ReadAllText($script:RunFile) | ConvertFrom-Json } catch { return @{ State = 'Busy' } }   # 正在寫入，下次再看
    $p = Get-Process -Id ([int]$j.pid) -ErrorAction SilentlyContinue
    if ($p -and $p.ProcessName -match '^(powershell|pwsh)$') { return @{ State = 'Running'; Url = [string]$j.url; Key = "$($j.pid) $($j.url)" } }
    return @{ State = 'Crashed' }
}

function Start-HubProcess {
    # 只留最近 10 次的啟動記錄
    Get-ChildItem -LiteralPath $script:JobsDir -Filter 'hub-run-*' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -Skip 18 | Remove-Item -Force -ErrorAction SilentlyContinue
    try { [IO.File]::Delete($script:RunFile) } catch { }   # 上次意外結束留下的
    $script:Log = Join-Path $script:JobsDir ('hub-run-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', ('"{0}"' -f (Join-Path $PSScriptRoot 'Hub-Web.ps1')),
        '-InstallationRoot', ('"{0}"' -f $InstallationRoot), '-DataDir', ('"{0}"' -f $DataDir))
    if (-not $script:HasDataDir) { $arguments = $arguments[0..7] }   # 沒指定時讓 Hub 用自己的預設位置
    $script:HubProc = Start-Process -FilePath 'powershell.exe' -ArgumentList $arguments -WorkingDirectory $InstallationRoot `
        -WindowStyle Hidden -PassThru -RedirectStandardOutput "$($script:Log).out" -RedirectStandardError "$($script:Log).err"
    $null = $script:HubProc.Handle   # 先取得 handle，結束後才讀得到 ExitCode
    $script:StartedAt = Get-Date
}

function Get-LogTail {
    $lines = @()
    foreach ($f in "$($script:Log).err", "$($script:Log).out") {
        try { $lines += @(Get-Content -LiteralPath $f -Tail 8 -ErrorAction Stop | Where-Object { $_.Trim() }) } catch { }
    }
    $text = ($lines -join "`n")
    if ($text.Length -gt 900) { $text = $text.Substring(0, 900) + '…' }
    return $text
}

# ---------------- 畫面 ----------------
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

function Show-Message([string]$Text, [string]$Buttons, [string]$Icon) {
    # 沒有主視窗，用置頂的擁有者視窗，訊息才不會被蓋住
    $owner = New-Object Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false }
    try { return [Windows.Forms.MessageBox]::Show($owner, $Text, 'Dev-Toolbox Hub', $Buttons, $Icon) } finally { $owner.Dispose() }
}

function New-HubIcon {
    $bmp = New-Object Drawing.Bitmap 32, 32
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $blue = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(37, 99, 235))
    $path = New-Object Drawing.Drawing2D.GraphicsPath
    $path.AddArc(1, 1, 12, 12, 180, 90); $path.AddArc(18, 1, 12, 12, 270, 90)
    $path.AddArc(18, 18, 12, 12, 0, 90); $path.AddArc(1, 18, 12, 12, 90, 90); $path.CloseFigure()
    $g.FillPath($blue, $path)
    $pen = New-Object Drawing.Pen ([Drawing.Color]::White), 3.2
    $g.DrawLines($pen, [Drawing.Point[]]@((New-Object Drawing.Point 8, 10), (New-Object Drawing.Point 14, 16), (New-Object Drawing.Point 8, 22)))
    $g.DrawLine($pen, 17, 23, 24, 23)
    $g.Dispose()
    return [Drawing.Icon]::FromHandle($bmp.GetHicon())
}

function Open-Hub([string]$ToolId) {
    $h = Get-HubState
    if ($h.State -eq 'Running') {
        # 這個 Hub 的視窗還開著就帶到前面，不再多開一個。記在檔案裡，再執行一次 Open-Web.bat 時也知道
        $opened = ''
        try { $opened = [IO.File]::ReadAllText($script:WindowFile) } catch { }
        if ($opened -ceq $h.Key -and (Show-HubWindow)) {
            if ($ToolId) { [void](Invoke-HubApi $h.Url '/api/focus' 'POST' @{ tool = $ToolId }) }
            return
        }
        try { [IO.File]::WriteAllText($script:WindowFile, $h.Key) } catch { }
        $s = Invoke-HubApi $h.Url '/api/settings'
        Open-HubWindow $h.Url ([bool](-not $s -or $s.settings.appWindow)) $ToolId
    } elseif ($script:Phase -eq 'Crashed') { Restart-Hub }
}

function Restart-Hub {
    if ($script:Phase -ne 'Crashed') { return }
    $script:OpenWhenReady = $true
    try { Start-HubProcess } catch { [void](Show-Message "無法啟動 Hub：$($_.Exception.Message)" 'OK' 'Error'); return }
    Set-Phase 'Starting'
}

function Close-Hub {
    $h = Get-HubState
    if ($h.State -ne 'Running') { if ($script:Phase -eq 'Crashed') { Exit-Tray 0 }; return }
    $r = Invoke-HubApi $h.Url '/api/tools/jobs/refresh' 'POST' @{} 5000   # 立刻重查一次；查不到就用上一次的
    if (-not $r -or -not $r.ok) { $r = Invoke-HubApi $h.Url '/api/tools' }
    $own = @($r.tools | Where-Object { $_.running -and $_.running.managed })
    $jobs = @(foreach ($t in @($r.tools)) { foreach ($j in @($t.jobs)) { if ($j) { "$($t.name)：$($j.title)" } } })
    $unsure = @($r.tools | Where-Object { $_.jobsInfo -and $_.jobsInfo.status -ne 'ok' } | ForEach-Object { $_.name })
    $stops = @($own | Where-Object { -not $_.running.keep } | ForEach-Object { $_.name })
    $stays = @($own | Where-Object { $_.running.keep } | ForEach-Object { $_.name })
    if ($stops.Count -or $jobs.Count -or $unsure.Count -or -not $r) {
        $text = '確定要關閉 Dev-Toolbox Hub？'
        if ($stops.Count) { $text += "`n`n會一起停止：$($stops -join '、')。進行中的工作會被中斷。" }
        if ($jobs.Count) { $text += "`n`n現在正在進行：`n$($jobs -join "`n")" }
        if ($unsure.Count) { $text += "`n`n查不到 $($unsure -join '、') 目前的工作狀態，可能還有工作在進行。" }
        if ($stays.Count) { $text += "`n`n會繼續執行：$($stays -join '、')。" }
        if ((Show-Message $text 'OKCancel' 'Warning') -ne 'OK') { return }
    }
    # 圖示在計時器發現 Hub 已關閉後才消失。Hub 忙碌時不會馬上關，太久沒有關才問要不要強制結束（Step-Tray）
    $script:ClosedHere = $true
    $script:CloseAskedAt = Get-Date
    Set-Phase 'Closing'
    Send-CloseRequest $h.Url 3000
}

# Hub 忙碌時，等不到回答就斷線的要求會被丟掉，所以關閉前每 2 秒重送一次
function Send-CloseRequest([string]$Url, [int]$TimeoutMs) {
    $answer = Invoke-HubApi $Url '/api/shutdown' 'POST' @{} $TimeoutMs
    $script:CloseSentAt = Get-Date
    if (-not $answer -or $answer.ok) { return }
    # Hub 拒絕關閉（例如正在安裝）
    $script:ClosedHere = $false
    Set-Phase 'Running'
    [void](Show-Message ([string]$answer.error.message) 'OK' 'Warning')
}

function Stop-FrozenHub {
    # 要求關閉後 20 秒還在執行
    $script:Timer.Stop()
    try {
        $answer = Show-Message "Hub 沒有回應，還沒關閉。`n`n要強制結束嗎？從 Hub 啟動的工具也可能一起停止，進行中的工作會被中斷。" 'YesNo' 'Warning'
        $h = Get-HubState
        if ($h.State -ne 'Running') { return }   # 等待回答時已經關閉
        if ($answer -eq 'Yes') {
            Stop-Process -Id ([int]($h.Key -split ' ')[0]) -Force
            try { [IO.File]::Delete($script:RunFile) } catch { }   # 使用者要關閉的，不算意外結束
        } else { $script:ClosedHere = $false; $script:CloseAskedAt = $null; Set-Phase 'Running' }
    } catch { [void](Show-Message "無法結束 Hub：$($_.Exception.Message)" 'OK' 'Error') }
    finally { $script:Timer.Start() }
}

function Set-Phase([string]$Phase) {
    $script:Phase = $Phase
    $script:Tray.Text = switch ($Phase) { 'Starting' { 'Dev-Toolbox Hub（啟動中）' } 'Running' { 'Dev-Toolbox Hub（執行中）' } 'Closing' { 'Dev-Toolbox Hub（關閉中）' } default { 'Dev-Toolbox Hub（已意外結束）' } }
    $script:MenuOpen.Enabled = $Phase -eq 'Running'
    $script:MenuRestart.Visible = $Phase -eq 'Crashed'
    $script:MenuClose.Text = if ($Phase -eq 'Crashed') { '結束' } else { '關閉 Hub' }
    $script:MenuClose.Enabled = $Phase -notin 'Starting', 'Closing'
}

function Exit-Tray([int]$Code) {
    $script:ExitCode = $Code
    $script:Timer.Stop()
    $script:Tray.Visible = $false
    [Windows.Forms.Application]::ExitThread()
}

# ---------------- 通知（Hub 寫在 hub-events.json） ----------------
function Read-HubEvents {
    # 檔案沒變就不重讀
    try {
        $stamp = [IO.File]::GetLastWriteTimeUtc($script:EventsFile).Ticks
        if ($stamp -eq $script:EventStamp) { return }
        $items = @(([IO.File]::ReadAllText($script:EventsFile) | ConvertFrom-Json).items)
        $script:EventStamp = $stamp
        $items
    } catch { }   # 還沒有檔案，或正在寫入：下次再看
}

function Step-HubEvents {
    $fresh = @(Read-HubEvents | Where-Object { $_ -and [long]$_.seq -gt $script:EventSeq })
    if (-not $fresh.Count) { return }
    $script:EventSeq = [long]$fresh[-1].seq
    $e = $fresh[-1]
    $title = [string]$e.title; $text = [string]$e.text
    if ($fresh.Count -gt 1) {
        $title = "$($fresh.Count) 則通知"
        $text = ($fresh | ForEach-Object { "$($_.title)　$(([string]$_.text -split "`n")[0])" }) -join "`n"
    }
    if ($text.Length -gt 250) { $text = $text.Substring(0, 249) + '…' }   # 通知最多 255 字
    if (-not $text) { $text = ' ' }
    $script:BalloonTool = [string]$e.tool
    $icon = if (@($fresh | Where-Object { $_.status -ne 'ok' }).Count) { 'Warning' } else { 'Info' }
    $script:Tray.ShowBalloonTip(10000, $title, $text, $icon)
}

function Step-Tray {
    $h = Get-HubState
    if ($script:Phase -eq 'Starting') {
        if ($h.State -eq 'Running') {
            Set-Phase 'Running'
            if ($script:OpenWhenReady) { Open-Hub }
            $script:EverRan = $true
            return
        }
        $exited = $script:HubProc.HasExited
        # 已有別的 Hub 在執行：Hub-Web.ps1 會自己打開它的畫面並正常結束
        if ($exited -and $script:HubProc.ExitCode -eq 0) { Exit-Tray 0; return }
        if ($exited -or ((Get-Date) - $script:StartedAt).TotalSeconds -gt 40) {
            $script:Timer.Stop()
            $why = if ($exited) { "結束代碼 $($script:HubProc.ExitCode)" } else { '40 秒內沒有完成啟動' }
            if (-not $exited) { try { $script:HubProc.Kill() } catch { } }
            [void](Show-Message "Hub 啟動失敗（$why）。`n`n$(Get-LogTail)`n`n完整記錄：$($script:Log).err" 'OK' 'Error')
            if ($script:EverRan) { Set-Phase 'Crashed'; $script:Timer.Start() } else { Exit-Tray 3 }
        }
        return
    }
    if ($script:Phase -notin 'Running', 'Closing') {
        if ($h.State -eq 'Running') { Set-Phase 'Running' }   # 使用者從別處重新開了 Hub
        return
    }
    if ($script:Phase -eq 'Closing' -and $h.State -eq 'Running') {
        if (((Get-Date) - $script:CloseAskedAt).TotalSeconds -gt 20) { Stop-FrozenHub }
        elseif (((Get-Date) - $script:CloseSentAt).TotalSeconds -gt 2) { Send-CloseRequest $h.Url 1000 }
        return
    }
    if ($h.State -eq 'Closed') {
        # 在頁面按「關閉 HUB」時，順便關掉它的獨立視窗；標題約 0.6 秒後才改，多找幾次
        $script:Timer.Stop()
        foreach ($i in 1..6) { Close-HubWindow -All:$script:ClosedHere; Start-Sleep -Milliseconds 400 }
        Exit-Tray 0
        return
    }
    if ($h.State -eq 'Running') { Step-HubEvents }
    if ($h.State -eq 'Crashed') {
        Set-Phase 'Crashed'
        $script:BalloonTool = ''
        $script:Tray.ShowBalloonTip(10000, 'Hub 意外結束', '點這裡重新啟動。從 Hub 啟動的工具可能也已停止。', 'Error')
    }
}

# ---------------- 單一實例 ----------------
$sha = [Security.Cryptography.SHA256]::Create()
$key = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($DataDir.ToLowerInvariant()))).Replace('-', '').Substring(0, 16)
$created = $false
$mutex = New-Object Threading.Mutex($true, "Local\DevToolboxHubTray-$key", [ref]$created)
if (-not $created) {
    # 圖示已經在了：只打開畫面。Hub 正好意外結束時，由原本的圖示負責重新啟動。
    $h = Get-HubState
    if ($h.State -eq 'Running') { if (-not $NoWindow) { Open-Hub } }
    elseif (-not $NoWindow) { [void](Show-Message 'Hub 目前沒有在執行。請用右下角通知區的 Dev-Toolbox 圖示重新啟動，或結束圖示後再開一次。' 'OK' 'Information') }
    exit 0
}

$script:ExitCode = 0
$script:EverRan = $false
$script:ClosedHere = $false
$script:CloseAskedAt = $null
$script:CloseSentAt = $null
$script:BalloonTool = ''
$script:EventStamp = 0L
$script:EventSeq = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()   # 圖示出現之前的通知不補
$script:OpenWhenReady = -not $NoWindow
$script:Tray = New-Object Windows.Forms.NotifyIcon
try {
    $menu = New-Object Windows.Forms.ContextMenuStrip
    $script:MenuOpen = $menu.Items.Add('打開 Hub')
    $script:MenuOpen.Font = New-Object Drawing.Font($script:MenuOpen.Font, [Drawing.FontStyle]::Bold)
    $script:MenuRestart = $menu.Items.Add('重新啟動 Hub')
    $menuLog = $menu.Items.Add('開啟記錄資料夾')
    [void]$menu.Items.Add('-')
    $script:MenuClose = $menu.Items.Add('關閉 Hub')
    $script:MenuOpen.add_Click({ Open-Hub })
    $script:MenuRestart.add_Click({ Restart-Hub })
    $menuLog.add_Click({ Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $script:JobsDir) })
    $script:MenuClose.add_Click({ Close-Hub })
    $script:Tray.Icon = New-HubIcon
    $script:Tray.ContextMenuStrip = $menu
    $script:Tray.add_DoubleClick({ Open-Hub })
    $script:Tray.add_BalloonTipClicked({ if ($script:Phase -eq 'Crashed') { Restart-Hub } else { Open-Hub $script:BalloonTool } })
    $script:Timer = New-Object Windows.Forms.Timer -Property @{ Interval = 500 }
    $script:Timer.add_Tick({ Step-Tray })

    if ((Get-HubState).State -eq 'Running') {
        # 已經有 Hub（例如用 hub.ps1 serve 開的）：直接接手顯示圖示
        Set-Phase 'Running'; $script:EverRan = $true
        if (-not $NoWindow) { Open-Hub }
    } else {
        Start-HubProcess
        Set-Phase 'Starting'
    }
    $script:Tray.Visible = $true
    if ($ReadyEvent) { try { [void][Threading.EventWaitHandle]::OpenExisting($ReadyEvent).Set() } catch { } }
    $script:Timer.Start()
    [Windows.Forms.Application]::Run()
} finally {
    $script:Tray.Visible = $false
    $script:Tray.Dispose()
    $mutex.ReleaseMutex()
}
exit $script:ExitCode
