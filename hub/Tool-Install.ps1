# Tool-Install.ps1 — 安裝、更新與切換版本。整段在背景 runspace 執行（Hub-Web.ps1 的 Start-UpdateJob），Hub 照常回應。
# 只有主迴圈才能碰的狀態（執行中的工具清單、啟動工具）用 Invoke-HubMain 請主迴圈做，做完才往下走。
# 需要先載入 Tool-Updates.ps1 與 Tool-Library.ps1，並設定 $InstallationRoot、$HubRoot、$ToolUpdateStore、$DataDir、$HubPort、$Link。

function Invoke-HubMain([string]$Name) {
    # 主迴圈在 Step-UpdateJob 看到 ask 就執行，再把 @{ value; error } 放進 answer
    $Link.answer = $null
    $Link.ask = $Name
    while (-not $Link.answer) { Start-Sleep -Milliseconds 40 }
    $answer = $Link.answer
    if ($answer.error) { throw $answer.error }
    return $answer.value
}

# 開始停止工具、替換檔案之前呼叫：已經按了取消就擲例外；通過之後就不能再取消。
# 由主迴圈決定，和取消的要求不會同時成立
function Enter-InstallSwitch { [void](Invoke-HubMain 'commit') }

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

# 沒有 /api/shutdown 的工具，不能請它自己關閉。Code Flow 只有建立索引時有工作在跑，
# 更新前的確認視窗已經列出來，所以和按「停止」一樣直接結束它。
$script:NoShutdownTools = @('code-flow')

# 請工具自己關閉並等它結束；沒有在期限內結束就回傳 $false，不強制結束
function Stop-RunningTool([string]$Url, [int]$ProcessId, [string]$Id) {
    try { $proc = [Diagnostics.Process]::GetProcessById($ProcessId) } catch { return $true }   # 已經不在了
    if ($script:NoShutdownTools -ccontains $Id) {
        try { & taskkill.exe /T /F /PID $ProcessId 2>&1 | Out-Null } catch { }
        return $proc.WaitForExit(5000)
    }
    [void](Invoke-ToolHttp "$Url/api/shutdown" 'POST' 1500)
    return $proc.WaitForExit(5000)
}

function Invoke-HubUpdate($Tool, $Offer) {
    $state = @{ process = $null; url = $null }
    $runFile = Join-Path $DataDir 'hub.json'
    $runBefore = try { [IO.File]::ReadAllText($runFile) } catch { $null }
    $result = Install-ToolRelease $ToolUpdateStore $Tool $Offer { Enter-InstallSwitch } {
        $dir = Resolve-ToolUpdateDir $ToolUpdateStore $Tool.Id $Tool.Version $Tool.Dir
        $entry = Join-Path $dir 'hub\Hub-Web.ps1'
        $log = Join-Path $DataDir ('jobs\hub-update-' + [guid]::NewGuid().ToString('N'))
        $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $entry),
            '-Force', '-InstallationRoot', ('"{0}"' -f $InstallationRoot), '-DataDir', ('"{0}"' -f $DataDir), '-TakeOverPort', $HubPort)
        $state.process = Start-Process -FilePath 'powershell.exe' -ArgumentList $arguments -WorkingDirectory $dir `
            -WindowStyle Hidden -PassThru -RedirectStandardOutput "$log.out" -RedirectStandardError "$log.err"
        $deadline = (Get-Date).AddSeconds(25)
        while ((Get-Date) -lt $deadline -and -not $state.process.HasExited) {
            $ready = Get-Content -LiteralPath "$log.out" -ErrorAction SilentlyContinue | Where-Object { $_ -match '^READY http://127\.0\.0\.1:\d+$' } | Select-Object -First 1
            if ($ready) {
                $url = $ready.Substring(6)
                $health = Invoke-ToolHttp "$url/api/health" 'GET' 1000
                if ($health.ok -and $health.id -ceq $Tool.Id -and $health.version -ceq $Offer.version -and $health.pid -eq $state.process.Id) {
                    $state.url = $url
                    return
                }
            }
            Start-Sleep -Milliseconds 250
        }
        throw "新版 Hub 啟動失敗，請查看 $log.err"
    } {
        # 新 Hub 啟動時已改寫 hub.json；先改回來再停掉它，通知區圖示才不會以為 Hub 意外結束
        if ($null -ne $runBefore) { try { [IO.File]::WriteAllText($runFile, $runBefore) } catch { } }
        if ($state.process -and -not $state.process.HasExited) { Stop-Process -Id $state.process.Id -Force }
    }
    # 新 Hub 會接手原本的 port；接不到時頁面改開 url（它目前的網址）
    return @{ version = $result.version; url = $state.url; pid = $state.process.Id }
}

function Install-CatalogTool($Tool, $Offer) {
    $holdStore = Join-Path $ToolUpdateStore $Tool.Id
    $hold = if ($Offer.hold) { [string]$Offer.version } else { '' }
    return (Install-ToolRelease $ToolUpdateStore $Tool $Offer { Enter-InstallSwitch } { Set-HeldToolVersion $holdStore $hold } { Set-HeldToolVersion $holdStore '' } -SharePython -AnyVersion:([bool]$Offer.pick))
}

function Invoke-ToolUpdate($Tool, $Offer, [bool]$RestartConfirmed) {
    $id = $Tool.Id
    $running = Invoke-HubMain 'status'
    if ($running -and -not $running.managed) { throw '請先關閉在 Hub 外啟動的工具，再重新更新。' }
    if ($running -and -not $RestartConfirmed) { throw '工具已開始執行，請重新檢查更新並確認重新啟動。' }
    $state = @{ stopped = $false }
    $store = if ($Tool.Source -eq 'import') { Get-ImportedToolStore $Tool.ImportPath $id } else { $ToolUpdateStore }
    $holdStore = Join-Path $store $id
    $holdBefore = Read-HeldToolVersion $holdStore
    $before = {
        Enter-InstallSwitch
        # 解壓可能要一段時間：這段期間在 Hub 外啟動、換過行程或沒有回應時（status 會擲例外），版本不變
        $now = Invoke-HubMain 'status'
        if ($now -and (-not $running -or -not $now.managed -or $now.pid -ne $running.pid)) { throw '工具在安裝期間啟動過，版本沒有變。請關閉它，再更新一次。' }
        if ($running) {
            # 下載期間可能又開始了工作，停止前再確認一次。全部更新有工作就跳過；單獨更新只放行確認視窗列過的工作
            $busy = Invoke-HubMain 'busy'
            if ($busy) {
                if ($Link.skipBusy) { $Link.skipped = $busy; throw $busy }
                throw "$busy，所以沒有停止工具，版本沒有變。請等工作完成，或再更新一次。"
            }
            # Let update fail if the tool refuses to stop, without force-killing active work.
            if (-not (Stop-RunningTool $running.url $running.pid $id)) { throw '這個工具沒有自己關閉，版本沒有變。請先按「停止」，再試一次。' }
            [void](Invoke-HubMain 'stopped')
            $state.stopped = $true
        }
        Set-HeldToolVersion $holdStore $(if ($Offer.hold) { $Offer.version } else { '' })
    }
    $after = {
        if ($Offer.pick -and [string](Invoke-HubMain 'version') -cne $Offer.version) { throw '切換後讀到的版本不符。' }
        if ($state.stopped) {
            $started = Invoke-HubMain 'start'
            $health = Invoke-ToolHttp "$($started.url)/api/health" 'GET' 2000
            if (-not $health.ok -or $health.id -cne $id) {
                if (-not (Stop-RunningTool $started.url $started.pid $id)) {
                    try { & taskkill.exe /T /F /PID $started.pid 2>&1 | Out-Null } catch { }
                }
                [void](Invoke-HubMain 'stopped')
                throw $(if ($Offer.pick) { '選定的版本未通過健康檢查。' } else { '新版未通過健康檢查。' })
            }
        }
    }
    $recover = {
        param($PointerError)
        Set-HeldToolVersion $holdStore $holdBefore
        # 指標改不回去時，啟動的會是剛才失敗的版本，所以讓工具停著
        if ($state.stopped -and -not $PointerError) { [void](Invoke-HubMain 'start') }
    }
    if ($Offer.stored) { return (Switch-StoredTool $store $Tool $Offer $before $after $recover) }
    return (Install-ToolRelease $store $Tool $Offer $before $after $recover -SharePython:($Tool.Source -eq 'managed') -AnyVersion:([bool]$Offer.pick))
}

# 切換到本機已有的版本（不下載）。bundled：改回工具資料夾內附的版本，只要拿掉版本指標。
function Switch-StoredTool([string]$Store, $Tool, $Offer, [scriptblock]$BeforeSwitch, [scriptblock]$AfterSwitch, [scriptblock]$Recover) {
    $toolStore = Join-Path $Store $Tool.Id
    [void][IO.Directory]::CreateDirectory($toolStore)
    $lock = [IO.File]::Open((Join-Path $toolStore 'update.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    $stage = Join-Path $toolStore ('.stage-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        foreach ($leftover in (Repair-ToolStore $toolStore $Tool.Id).leftovers) { try { [IO.Directory]::Delete($leftover, $true) } catch { } }
        if (-not $Offer.bundled -and -not (Test-StoredToolVersion $toolStore $Tool.Id $Offer.version)) { throw '本機的這個版本已經不在或不完整，請重新選擇。' }
        $previous = Read-ActiveToolVersion $toolStore
        [void][IO.Directory]::CreateDirectory($stage)
        Write-UpdateJournal $toolStore $previous $(if ($Offer.bundled) { '' } else { $Offer.version }) $Tool.Version
        try {
            & $BeforeSwitch
            Write-ActiveToolVersion $toolStore $(if ($Offer.bundled) { '' } else { $Offer.version }) $stage
            & $AfterSwitch
        } catch {
            $failure = $_
            $pointerError = Restore-ActiveToolVersion $toolStore $previous $stage
            if (-not $pointerError) { Remove-UpdateJournal $toolStore }
            try { & $Recover $pointerError } catch {
                throw "$($failure.Exception.Message) $(if ($pointerError) { $pointerError } else { '已改回原本的版本，但重新啟動失敗' })：$($_.Exception.Message)"
            }
            if ($pointerError) { throw "$($failure.Exception.Message) $pointerError" }
            throw $failure
        }
        Remove-UpdateJournal $toolStore
        return [pscustomobject]@{ version = $Offer.version }
    } finally {
        try { if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) } } catch { }
        $lock.Dispose()
    }
}

# 一個安裝工作的全部步驟；進度寫進 $Link（stage、received）
function Invoke-UpdateWork($Tool, $Offer, [string]$Kind, [bool]$Restart, [string]$ZipPath) {
    try {
        if (-not $Offer.stored) {
            try {
                Get-ToolReleaseFile $Offer $ZipPath 600000 $Link
                $Link.stage = 'verify'
                if ((Get-Item -LiteralPath $ZipPath).Length -ne [long]$Offer.size -or (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash -ne $Offer.sha256) {
                    throw '下載檔案大小或 SHA-256 與 Release 不符。'
                }
            } catch {
                $ex = $_.Exception; while ($ex.InnerException) { $ex = $ex.InnerException }
                throw "下載失敗：$($ex.Message)"
            }
            $Offer | Add-Member -NotePropertyName preparedZip -NotePropertyValue $ZipPath -Force
            $Offer | Add-Member -NotePropertyName progress -NotePropertyValue $Link -Force   # 解壓中也看有沒有取消
        }
        $Link.stage = 'install'
        switch ($Kind) {
            'hub' { return (Invoke-HubUpdate $Tool $Offer) }
            'catalog' { return (Install-CatalogTool $Tool $Offer) }
            default { return (Invoke-ToolUpdate $Tool $Offer $Restart) }
        }
    } finally {
        if ($ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
    }
}
