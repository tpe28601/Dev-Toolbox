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
# 兩次查詢之間就開始又結束的工作（例如一開始就失敗）不會出現在 $Before，靠 $Seen 找出來。
# $Seen 由呼叫端保留：ready（第一次只記下已經結束的，不算剛結束）、done（Build Runner 已結束的 id）、last（其他工具最後看過的 id）
function Get-ToolJobs([string]$ToolId, [string]$Url, $Before, $Seen = @{}) {
    $active = @(); $ended = @()
    $done = { param($job, $status, $detail) [pscustomobject]@{ id = $job.id; title = $job.title; status = $status; detail = [string]$detail; startedAt = $job.startedAt } }
    switch ($ToolId) {
        'build-runner' {
            $rows = @((Get-JobJson "$Url/api/jobs").result | Where-Object { $_ })
            $doneIds = @{}
            foreach ($r in $rows) {
                $title = (@($r.workspace, $r.recipe) | Where-Object { $_ }) -join ' · '
                if (-not $title) { $title = '建置' }
                if ($r.state -in 'running', 'queued') {
                    $active += New-ToolJob $r.id $r.state $title ([string]$r.step) (ConvertTo-JobTime $r.startedAt)
                } else {
                    $doneIds[[string]$r.id] = $true
                    $was = @($Before | Where-Object { $_.id -ceq [string]$r.id })
                    if (-not $was.Count -and $Seen.ready -and -not $Seen.done.ContainsKey([string]$r.id)) { $was = @(New-ToolJob $r.id 'ended' $title '' 0) }
                    foreach ($b in $was) {
                        if (-not $b.startedAt) { $b.startedAt = ConvertTo-JobTime $r.startedAt }
                        $ended += & $done $b $(switch ($r.state) { 'success' { 'ok' } 'stopped' { 'stopped' } default { 'fail' } }) $r.message
                    }
                }
            }
            $Seen.done = $doneIds
        }
        'code-flow' {
            $j = (Get-JobJson "$Url/api/job").job
            if ($j.state -eq 'running') {
                $active += New-ToolJob ([string]$j.id) 'running' "建立索引 · $($j.platform)" ([string]$j.message) (ConvertTo-JobTime $j.startedAt)
            }
            $was = @()
            if ($j.id -and $j.state -ne 'running') {
                $was = @($Before | Where-Object { $_.id -ceq [string]$j.id })
                if (-not $was.Count -and $Seen.ready -and $Seen.last -ne $j.id) { $was = @(New-ToolJob ([string]$j.id) 'ended' "建立索引 · $($j.platform)" '' (ConvertTo-JobTime $j.startedAt)) }
                $Seen.last = $j.id
            }
            foreach ($b in $was) {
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
            if ($Seen.ready) {
                # 工作 id 是連號：從最後看過的往後查，查到還在跑的或還沒有的就停
                for ($n = [int]$Seen.last + 1; ; $n++) {
                    try { $r = Get-JobJson "$Url/api/jobs?id=$n&cursor=2147483647" }
                    catch {
                        $reply = $_.Exception.GetBaseException().Response
                        if (-not $reply -or [int]$reply.StatusCode -ne 404) {
                            if ($ended.Count) { break }   # 先把已經查到的結果交出去，沒查到的下一輪再查
                            throw
                        }
                        if ($j -and [int]$j.id -gt $n) { continue }   # 太舊、工具已經清掉的
                        break
                    }
                    if ($r.state -eq 'Running') { break }
                    $Seen.last = $n
                    if ($r.kind -eq 'sync-preview') { continue }
                    $b = @($Before | Where-Object { $_.id -ceq [string]$n }) | Select-Object -First 1
                    if (-not $b) { $b = New-ToolJob ([string]$n) 'ended' (Get-GitRefJobTitle $r.kind) '' (ConvertTo-JobTime $r.startedAt) }
                    $failed = if ($null -ne $r.result.failed) { @($r.result.failed).Count } else { 0 }
                    $status = if ($r.state -eq 'Cancelled') { 'stopped' } elseif ($r.state -ne 'Done' -or $failed) { 'fail' } else { 'ok' }
                    $ended += & $done $b $status $(if ($r.error) { $r.error } elseif ($failed) { "失敗 $failed 個" })
                }
            } else {
                $ids = @((Get-JobJson "$Url/api/jobs/history").items | Where-Object { $_ } | ForEach-Object { [int]$_.id }) + 0
                $Seen.last = ($ids | Measure-Object -Maximum).Maximum
                if ($j -and [int]$j.id -gt $Seen.last) { $Seen.last = [int]$j.id - 1 }
            }
        }
    }
    $Seen.ready = $true
    $active = @($active | Where-Object { @($ended.id) -cnotcontains $_.id })   # 查詢途中剛好結束的
    return @{ active = $active; ended = $ended }
}

# 背景迴圈。$Watch：targets（主迴圈給的 id → 網址）、runs（id → 這次執行的代號，重新啟動會變）、jobs（id → 進行中的工作）、ended（剛結束的工作，主迴圈取走）、
# state（id → @{ ok; at＝最後一次查到的時間; since＝開始查不到的時間; round＝查到時的 ask }，epoch ms）、ask／done（要求立刻查一輪的編號）、stop
function Invoke-JobWatch($Watch) {
    $seen = @{}   # id → @{ run; ready; done; last }
    while (-not $Watch.stop) {
        $asked = $Watch.ask
        $targets = $Watch.targets
        foreach ($id in @($Watch.jobs.Keys)) { if (-not $targets.ContainsKey($id)) { $Watch.jobs.Remove($id) } }   # 工具已停止
        foreach ($id in @($Watch.state.Keys)) { if (-not $targets.ContainsKey($id)) { $Watch.state.Remove($id) } }
        foreach ($id in @($targets.Keys)) {
            if ($Watch.stop) { return }
            try {
                $run = [string]$Watch.runs[$id]
                if (-not $seen[$id]) { $seen[$id] = @{ run = $run; ready = $false; done = @{}; last = 0 } }
                elseif ($seen[$id].run -cne $run) {
                    # 工具重新啟動過。Code Flow 的編號從頭算，之後看到的都是新工作；Git Ref Manager 重新從記錄取編號
                    $seen[$id].run = $run; $seen[$id].last = 0
                    if ($id -eq 'git-ref-manager') { $seen[$id].ready = $false }
                }
                $r = Get-ToolJobs $id $targets[$id] $Watch.jobs[$id] $seen[$id]
                $Watch.jobs[$id] = @($r.active)
                foreach ($e in @($r.ended)) { [void]$Watch.ended.Add([pscustomobject]@{ tool = $id; job = $e }) }
                $Watch.state[$id] = @{ ok = $true; at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); since = 0L; round = $asked }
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
