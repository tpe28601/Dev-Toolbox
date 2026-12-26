# 安裝到一半程式被結束或斷電，下次啟動時要回到原本的版本。由 recovery_test.py 執行；參數是暫存資料夾
param([string]$Root, [string]$KillAt)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
foreach ($f in 'Tool-Updates.ps1', 'Tool-Library.ps1', 'Tool-Install.ps1') { . (Join-Path $repo "hub/$f") }
Add-Type -AssemblyName System.IO.Compression.FileSystem

$id = 'git-ref-manager'
$store = Join-Path $Root 'updates'
$dir = Join-Path $store $id
$tool = [pscustomobject]@{ Id = $id; Version = '0.0.1'; Dir = '' }
function Write-Text($path, $text) { [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path)); [IO.File]::WriteAllText($path, $text) }
function Read-Text($name) { $p = Join-Path $dir $name; if ([IO.File]::Exists($p)) { [IO.File]::ReadAllText($p) } else { '（沒有）' } }
function Add-Version($path, $version, $mark) {
    Write-Text (Join-Path $path 'tool.json') ('{"specVersion":1,"kind":"tool","id":"' + $id + '","name":"g","version":"' + $version + '","runtime":{"kind":"powershell"},"web":{"entry":"web.ps1","defaultPort":8720,"health":"/api/health"}}')
    Write-Text (Join-Path $path 'web.ps1') $mark
}
function Get-Mark($version) { Read-Text "$version/web.ps1" }

if ($KillAt) {   # 在另一個行程執行安裝，做到指定的步驟時直接結束自己
    $kill = { [Diagnostics.Process]::GetCurrentProcess().Kill(); Start-Sleep 30 }
    $before = if ($KillAt -eq 'before') { $kill } else { { Set-HeldToolVersion $dir '0.0.2' } }
    if ($KillAt -eq 'switch') { [void](Switch-StoredTool $store $tool ([pscustomobject]@{ version = '0.0.2' }) $before $kill {}); return }
    if ($KillAt -eq 'bundled') { [void](Switch-StoredTool $store $tool ([pscustomobject]@{ version = '0.0.1'; bundled = $true }) { Set-HeldToolVersion $dir '' } $kill {}); return }
    $zip = Join-Path $Root 'new.zip'
    $offer = [pscustomobject]@{ version = '0.0.2'; size = (Get-Item $zip).Length; sha256 = (Get-FileHash $zip -Algorithm SHA256).Hash; preparedZip = $zip }
    [void](Install-ToolRelease $store $tool $offer $before $kill {} -AnyVersion)
    return
}

$script:failed = 0
function Test-Case($name, $actual, $expected) {
    if ("$actual" -ceq "$expected") { "PASS $name" } else { $script:failed++; "FAIL $name：得到「$actual」，應該是「$expected」" }
}
function New-Case([switch]$Stored, [string]$Active = '0.0.1') {
    if ([IO.Directory]::Exists($store)) { [IO.Directory]::Delete($store, $true) }
    Add-Version "$dir/0.0.1" '0.0.1' 'one'
    if ($Stored) { Add-Version "$dir/0.0.2" '0.0.2' 'old two' }
    if ($Active) { Write-Text "$dir/active.txt" $Active }
    $payload = Join-Path $Root 'payload'
    if ([IO.Directory]::Exists($payload)) { [IO.Directory]::Delete($payload, $true) }
    Add-Version $payload '0.0.2' 'new two'
    [IO.File]::Delete((Join-Path $Root 'new.zip'))
    [IO.Compression.ZipFile]::CreateFromDirectory($payload, (Join-Path $Root 'new.zip'))
}
function Stop-InstallAt($step) {
    $exe = (Get-Process -Id $PID).Path
    & $exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -Root $Root -KillAt $step 2>&1 | Out-Null
}
# 模擬連續兩次啟動，回傳「版本指標 停住的版本 新舊檔案 剩下的紀錄和暫存」
function Restart-Hub {
    foreach ($n in 1, 2) {
        $r = Restore-InterruptedUpdate $store $id
        foreach ($d in $r.leftovers) { [IO.Directory]::Delete($d, $true) }
    }
    $left = @(Get-ChildItem -LiteralPath $dir -Force | Where-Object { $_.Name -like '.stage-*' -or $_.Name -eq 'previous.txt' }).Count
    "$(Read-Text 'active.txt') $(Read-HeldToolVersion $dir) $(Get-Mark '0.0.2') $left"
}

New-Case; Stop-InstallAt 'after'
Test-Case '中斷時已經指向新版' (Read-Text 'active.txt') '0.0.2'
Test-Case '新版還沒確認就中斷' (Restart-Hub) '0.0.1  new two 0'
New-Case; Write-Text "$dir/pinned.txt" '0.0.1'; Stop-InstallAt 'after'
Test-Case '停住的版本一起改回' (Restart-Hub) '0.0.1 0.0.1 new two 0'
New-Case -Active ''; Stop-InstallAt 'after'
Test-Case '第一次安裝就中斷' (Restart-Hub) '（沒有）  new two 0'
New-Case -Stored; Stop-InstallAt 'after'
Test-Case '重裝本機已有的版本' (Restart-Hub) '0.0.1  old two 0'
New-Case -Stored; Stop-InstallAt 'switch'
Test-Case '切換版本時中斷' (Restart-Hub) '0.0.1  old two 0'
New-Case -Stored -Active '0.0.2'; Stop-InstallAt 'bundled'
Test-Case '切換到內附版時中斷' (Restart-Hub) '0.0.2  old two 0'
New-Case; Stop-InstallAt 'before'
Test-Case '還沒切換就中斷' (Restart-Hub) '0.0.1  （沒有） 0'

New-Case; Stop-InstallAt 'after'; Write-Text "$dir/active.txt" ''
Test-Case '指標變成空檔' (Restart-Hub) '0.0.1  new two 0'
New-Case; Stop-InstallAt 'after'; Add-Version "$dir/0.0.3" '0.0.3' 'three'; Write-Text "$dir/active.txt" '0.0.3'
Test-Case '中斷後用舊版更新程式更新過' (Restart-Hub) '0.0.3  new two 0'

New-Case -Stored; Write-Text "$dir/active.txt" "`0`0`0`0`0"; Add-Version "$dir/0.0.9" '0.0.8' 'wrong'
Test-Case '指標壞掉、沒有紀錄：用最新的完整版本' (Restart-Hub) '0.0.2  old two 0'
New-Case; Write-Text "$dir/active.txt" '0.0.5'
Test-Case '指標指到不存在的版本' (Restart-Hub) '0.0.1  （沒有） 0'
New-Case -Active ''
Test-Case '沒有指標時不動' (Restart-Hub) '（沒有）  （沒有） 0'

New-Case -Stored; [void][IO.Directory]::CreateDirectory("$dir/.stage-0123abcd"); [IO.Directory]::Move("$dir/0.0.2", "$dir/.stage-0123abcd/stale")
Test-Case '搬走後就中斷，把唯一的一份搬回來' (Restart-Hub) '0.0.1  old two 0'

New-Case; Stop-InstallAt 'after'
$lock = [IO.File]::Open("$dir/update.lock", 'OpenOrCreate', 'ReadWrite', 'None')
$r = Restore-InterruptedUpdate $store $id
Test-Case '另一個安裝正在進行時不動' "$(Read-Text 'active.txt') $($r.leftovers.Count)" '0.0.2 0'
$lock.Dispose()

New-Case; Stop-InstallAt 'after'
Test-Case '紀錄裡有更新前實際使用的版本' ((Read-Text 'previous.txt') -replace "`n", '|') '0.0.1|0.0.2||0.0.1|'
[void](Restart-Hub)
Test-Case '改回後不留下沒有完成的指定版本' (Read-Text 'pinned.txt') '（沒有）'
New-Case; Write-Text "$dir/pinned.txt" '0.0.1'; Stop-InstallAt 'after'; [void](Restart-Hub)
Test-Case '指定的版本比內附版舊，改回後仍然使用' (Resolve-HubToolDir $store $id '0.0.3' 'bundled') (Join-Path $dir '0.0.1')

New-Case -Stored; Write-Text "$dir/active.txt" ''; Write-Text "$dir/pinned.txt" '0.0.1'
Test-Case '指標壞掉時用指定的版本' (Restart-Hub) '0.0.1 0.0.1 old two 0'
New-Case -Stored; Write-Text "$dir/active.txt" ''; Write-Text "$dir/pinned.txt" '0.0.7'
Test-Case '指標壞掉、指定的版本也不在：用最新的完整版本' (Restart-Hub) '0.0.2  old two 0'
New-Case -Stored; Write-Text "$dir/active.txt" ''; [IO.File]::Delete("$dir/0.0.2/web.ps1")
Test-Case '指標壞掉時不用缺少程式的版本' (Restart-Hub) '0.0.1  （沒有） 0'

New-Case; Write-Text "$dir/.stage-0123abcd/stale/web.ps1" 'only copy'
Test-Case '認不出來的備份不刪除' "$(Restart-Hub) $(Read-Text '.stage-0123abcd/stale/web.ps1')" '0.0.1  （沒有） 1 only copy'
New-Case; Write-Text "$dir/0.0.2/junk" 'x'; Add-Version "$dir/.stage-0123abcd/stale" '0.0.2' 'old two'
Test-Case '版本資料夾壞掉時換回完整的備份' (Restart-Hub) '0.0.1  old two 0'
New-Case -Stored; Add-Version "$dir/.stage-0123abcd/stale" '0.0.2' 'older two'
Test-Case '已經裝好、只差刪除舊檔' (Restart-Hub) '0.0.1  old two 0'

if ($env:OS -eq 'Windows_NT') {   # 其他系統可以搬動使用中的檔案，測不到
    New-Case -Stored; Stop-InstallAt 'after'
    $hold = [IO.File]::Open("$dir/0.0.2/web.ps1", 'Open', 'Read', 'Read')
    $first = Restart-Hub
    $hold.Dispose()
    Test-Case '新檔案被占用時備份和紀錄都留著，放開後換回來' "$first / $(Restart-Hub)" '0.0.1  new two 2 / 0.0.1  old two 0'
} else { 'PASS 新檔案被占用（只在 Windows 測）' }

. (Join-Path $repo 'hub/Tool-Cleanup.ps1')
New-Case -Stored -Active '0.0.3'; Add-Version "$dir/0.0.3" '0.0.3' 'three'
Test-Case '清理舊版：保留目前版和前一版' "$((Get-ToolCleanupProduct $store $id @()).cleanable.version)" '0.0.1'
Write-UpdateJournal $dir '0.0.1' '0.0.3' '0.0.1'
Test-Case '清理舊版：更新沒有完成時整個略過' "$((Get-ToolCleanupProduct $store $id @()).cleanable.version)" ''

# 新版可能已經升級資料，舊版打不開（KVM Scope 0.8.0）
function Test-DataFloor($name, $from, $to, $current, $active, $expected) {
    $script:id = 'kvm-scope'; $script:dir = Join-Path $store $id
    if ([IO.Directory]::Exists($store)) { [IO.Directory]::Delete($store, $true) }
    foreach ($v in '0.7.0', '0.8.0', '0.8.1') { Add-Version "$dir/$v" $v $v }
    if ($to) { Write-UpdateJournal $dir $from $to $current }
    Write-Text "$dir/active.txt" $active
    if (-not $to) { Write-Text "$dir/pinned.txt" $from }
    [void](Restart-Hub)
    Test-Case $name "$(Read-Text 'active.txt') $(Read-Text 'previous.txt')" "$expected （沒有）"
}
$saved = $id, $dir
Test-DataFloor '跨過資料升級的更新中斷：留在新版' '0.7.0' '0.8.1' '0.7.0' '0.8.1' '0.8.1'
Test-DataFloor '跨過資料升級、指標變成空檔：用新版' '0.7.0' '0.8.1' '0.7.0' '' '0.8.1'
Test-DataFloor '從內附版跨過資料升級：留在新版' '' '0.8.1' '0.7.0' '0.8.1' '0.8.1'
Test-DataFloor '沒有跨過資料升級：照常改回' '0.8.0' '0.8.1' '0.8.0' '0.8.1' '0.8.0'
Test-DataFloor '還沒切換就中斷：不換版本' '0.7.0' '0.8.1' '0.7.0' '0.7.0' '0.7.0'
Test-DataFloor '第一次安裝中斷：照常改回' '' '0.8.1' '' '0.8.1' '（沒有）'
Test-DataFloor '指標壞掉、指定的版本打不開資料：用最新版' '0.7.0' '' '' '' '0.8.1'
$id, $dir = $saved

$zip = Join-Path $Root 'new.zip'
$offer = { [pscustomobject]@{ version = '0.0.2'; size = (Get-Item $zip).Length; sha256 = (Get-FileHash $zip -Algorithm SHA256).Hash; preparedZip = $zip } }
New-Case; [void](Install-ToolRelease $store $tool (& $offer) {} {} {} -AnyVersion)
Test-Case '正常安裝不留紀錄' "$(Read-Text 'active.txt') $(Read-Text 'previous.txt')" '0.0.2 （沒有）'
New-Case; try { [void](Install-ToolRelease $store $tool (& $offer) {} { throw '健康檢查失敗' } {} -AnyVersion) } catch { }
Test-Case '安裝失敗改回後不留紀錄' "$(Read-Text 'active.txt') $(Read-Text 'previous.txt')" '0.0.1 （沒有）'
New-Case; Stop-InstallAt 'after'
[IO.File]::Delete($zip); [IO.Compression.ZipFile]::CreateFromDirectory((Join-Path $Root 'payload'), $zip)
try { [void](Install-ToolRelease $store $tool (& $offer) {} { throw '健康檢查失敗' } {} -AnyVersion) } catch { }
Test-Case '中斷後直接再裝一次又失敗' (Restart-Hub) '0.0.1  new two 0'
exit $script:failed
