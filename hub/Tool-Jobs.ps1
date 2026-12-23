# Tool-Jobs.ps1 — 查各工具進行中的工作，並找出剛結束的工作。
# 在背景 runspace 執行（Hub-Web.ps1 的 Start-JobWatch），工具回應慢也不會卡住 Hub。
# 只用各工具現有的 API；每個工具的格式不同，在這裡轉成同一種：
#   @{ id; state = running|queued; title; detail; startedAt（epoch ms，0＝不明）; percent（-1＝不明） }

$script:JobToolIds = @('build-runner', 'code-flow', 'git-ref-manager')   # 會回報進行中工作的工具

function Get-JobJson([string]$Url) {
    $req = [Net.HttpWebRequest]::Create($Url)
    $req.Timeout = 3000; $req.ReadWriteTimeout = 3000; $req.Proxy = $null
    $resp = $req.GetResponse()
    try {
        $reader = New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)
        return ($reader.ReadToEnd() | ConvertFrom-Json)
    } finally { $resp.Close() }
}

function ConvertTo-JobTime($Value) {
    # ISO8601、'yyyy-MM-dd HH:mm:ss'（本地時間）或 epoch 秒數
    if ($null -eq $Value -or $Value -eq '') { return 0L }
    try {
        if ($Value -is [datetime]) { return ([DateTimeOffset]$Value).ToUnixTimeMilliseconds() }
        if ($Value -is [string]) { return [DateTimeOffset]::Parse($Value, [Globalization.CultureInfo]::InvariantCulture).ToUnixTimeMilliseconds() }
        return [long]([double]$Value * 1000)
    } catch { return 0L }
}

function New-ToolJob([string]$Id, [string]$State, [string]$Title, [string]$Detail, [long]$StartedAt, [int]$Percent = -1) {
    [pscustomobject]@{ id = $Id; state = $State; title = $Title; detail = $Detail; startedAt = $StartedAt; percent = $Percent }
}

function Get-GitRefJobTitle([string]$Kind) {
    switch ($Kind) { 'sync-apply' { '本地同步' } 'fetch' { '抓取遠端' } 'worktree' { '建工作樹' } default { $Kind } }
}

# 回傳 @{ active = 進行中的工作; ended = 剛才還在進行、現在結束的工作（status＝ok|fail|stopped） }。$Before：上一次的 active
function Get-ToolJobs([string]$ToolId, [string]$Url, $Before) {
    $active = @(); $ended = @()
    $done = { param($job, $status, $detail) [pscustomobject]@{ id = $job.id; title = $job.title; status = $status; detail = [string]$detail; startedAt = $job.startedAt } }
    switch ($ToolId) {
        'build-runner' {
            $rows = @((Get-JobJson "$Url/api/jobs").result | Where-Object { $_ })
            foreach ($r in $rows) {
                $title = (@($r.workspace, $r.recipe) | Where-Object { $_ }) -join ' · '
                if (-not $title) { $title = '建置' }
                if ($r.state -in 'running', 'queued') {
                    $active += New-ToolJob $r.id $r.state $title ([string]$r.step) (ConvertTo-JobTime $r.startedAt)
                } else {
                    foreach ($b in @($Before | Where-Object { $_.id -ceq [string]$r.id })) {
                        if (-not $b.startedAt) { $b.startedAt = ConvertTo-JobTime $r.startedAt }
                        $ended += & $done $b $(switch ($r.state) { 'success' { 'ok' } 'stopped' { 'stopped' } default { 'fail' } }) $r.message
                    }
                }
            }
        }
        'code-flow' {
            $j = (Get-JobJson "$Url/api/job").job
            if ($j.state -eq 'running') {
                $active += New-ToolJob ([string]$j.id) 'running' "建立索引 · $($j.platform)" ([string]$j.message) (ConvertTo-JobTime $j.startedAt)
            }
            foreach ($b in @($Before | Where-Object { $_.id -ceq [string]$j.id -and $j.state -ne 'running' })) {
                $ended += & $done $b $(switch ($j.state) { 'done' { 'ok' } 'stopped' { 'stopped' } default { 'fail' } }) $j.error.message
            }
        }
        'git-ref-manager' {
            $j = (Get-JobJson "$Url/api/state").activeJob
            # 同步預覽是畫面自動跑的，不算工作
            if ($j -and $j.kind -ne 'sync-preview') {
                $percent = if ([int]$j.total -gt 0) { [Math]::Min(100, [int](100 * [int]$j.done / [int]$j.total)) } else { -1 }
                $active += New-ToolJob ([string]$j.id) 'running' (Get-GitRefJobTitle $j.kind) ([string]$j.phase) (ConvertTo-JobTime $j.startedAt) $percent
            }
            foreach ($b in @($Before | Where-Object { $_ -and $_.id -cne [string]$j.id })) {
                $r = Get-JobJson "$Url/api/jobs?id=$($b.id)&cursor=2147483647"
                $failed = if ($null -ne $r.result.failed) { @($r.result.failed).Count } else { 0 }
                $status = if ($r.state -eq 'Cancelled') { 'stopped' } elseif ($r.state -ne 'Done' -or $failed) { 'fail' } else { 'ok' }
                $ended += & $done $b $status $(if ($r.error) { $r.error } elseif ($failed) { "失敗 $failed 個" })
            }
        }
    }
    return @{ active = $active; ended = $ended }
}

# 背景迴圈。$Watch：targets（主迴圈給的 id → 網址）、jobs（id → 進行中的工作）、ended（剛結束的工作，主迴圈取走）、
# state（id → @{ ok; at＝最後一次查到的時間; since＝開始查不到的時間 }，epoch ms）、ask／done（要求立刻查一輪的編號）、stop
function Invoke-JobWatch($Watch) {
    while (-not $Watch.stop) {
        $asked = $Watch.ask
        $targets = $Watch.targets
        foreach ($id in @($Watch.jobs.Keys)) { if (-not $targets.ContainsKey($id)) { $Watch.jobs.Remove($id) } }   # 工具已停止
        foreach ($id in @($Watch.state.Keys)) { if (-not $targets.ContainsKey($id)) { $Watch.state.Remove($id) } }
        foreach ($id in @($targets.Keys)) {
            if ($Watch.stop) { return }
            try {
                $r = Get-ToolJobs $id $targets[$id] $Watch.jobs[$id]
                $Watch.jobs[$id] = @($r.active)
                foreach ($e in @($r.ended)) { [void]$Watch.ended.Add([pscustomobject]@{ tool = $id; job = $e }) }
                $Watch.state[$id] = @{ ok = $true; at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); since = 0L }
            } catch {
                # 忙碌或正在關閉：保留上一次的結果並記下查不到，畫面會標示過期
                $last = $Watch.state[$id]
                $since = if ($last -and -not $last.ok) { $last.since } else { [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
                $Watch.state[$id] = @{ ok = $false; at = $(if ($last) { $last.at } else { 0L }); since = $since }
            }
        }
        $Watch.done = $asked
        for ($i = 0; $i -lt 15 -and -not $Watch.stop -and $Watch.ask -eq $asked; $i++) { Start-Sleep -Milliseconds 200 }
    }
}
