# Release sources are explicit so local and private tools stay outside the public update channel.
$script:ToolReleaseRepos = @{
    'agents-cfg-manager' = 'tpe28601/cfg-manager'
    'build-runner' = 'tpe28601/build-runner'
    'code-flow' = 'tpe28601/code-flow'
    'git-ref-manager' = 'tpe28601/git-ref-manager'
    'key-manager' = 'tpe28601/key-manager'
    'kvm-scope' = 'tpe28601/kvm-scope'
    'hlk-viewer' = 'tpe28601/hlk-viewer'
    'script-editor' = 'tpe28601/script-editor'
    'dev-toolbox' = 'tpe28601/Dev-Toolbox'
}
$script:MaxToolZipBytes = 100MB
$script:MaxToolManifestBytes = 16KB
$script:PortablePythonToolIds = @('build-runner', 'code-flow', 'hlk-viewer', 'key-manager', 'kvm-scope', 'script-editor')

function Get-ToolUpdateStore([string]$Root, [string]$DataRoot) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath($Root).ToUpperInvariant())
        $key = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '')
        return (Join-Path $DataRoot "tool-updates\$key")
    } finally { $sha.Dispose() }
}

function Get-LegacyHubUpdateStore([string]$Root, [string]$DataRoot) {
    $marker = Join-Path $Root '.dev-toolbox-id'
    if ([IO.File]::Exists($marker)) {
        try {
            $id = [IO.File]::ReadAllText($marker).Trim()
            if ($id -cmatch '^[0-9A-F]{64}$') { return (Join-Path $DataRoot "tool-updates\$id") }
        } catch { }
    }
    return (Get-ToolUpdateStore $Root $DataRoot)
}

function Get-ToolVersionStore([string]$Root, [string]$Id, [string]$Version) {
    $product = Split-Path -Parent $Root
    if (-not $product -or (Split-Path -Leaf $product) -ne $Id -or (Split-Path -Leaf $Root) -ne $Version) { return }
    $store = Split-Path -Parent $product
    $leaf = Split-Path -Leaf $store
    if ($leaf -eq 'updates' -or ($leaf -cmatch '^[A-F0-9]{64}$' -and
        (Split-Path -Leaf (Split-Path -Parent $store)) -eq 'tool-updates')) { return $store }
}

function Copy-ToolUpdateTree([string]$Source, [string]$Destination) {
    $item = Get-Item -LiteralPath $Source -Force -ErrorAction Stop
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Update contains a linked path: $Source" }
    if (-not $item.PSIsContainer) {
        [IO.File]::Copy($Source, $Destination)
        return
    }
    [void][IO.Directory]::CreateDirectory($Destination)
    foreach ($child in Get-ChildItem -LiteralPath $Source -Force -ErrorAction Stop) {
        Copy-ToolUpdateTree $child.FullName (Join-Path $Destination $child.Name)
    }
}

function Get-PortableUpdateStore([string]$Root, [string]$LegacyStore, [string]$ToolId, [string]$StandaloneUpdater) {
    $portable = Join-Path $Root 'updates'
    if ([IO.Directory]::Exists($portable)) { return $portable }
    $stage = Join-Path $Root ('.updates-' + [guid]::NewGuid().ToString('N') + '.tmp')
    $locks = @()
    try {
        $ids = if ($ToolId) { @($ToolId) } else { $script:ToolReleaseRepos.Keys }
        foreach ($id in $ids) {
            $source = Join-Path $LegacyStore $id
            if ([IO.Directory]::Exists($source)) {
                $locks += [IO.File]::Open((Join-Path $source 'update.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
            }
        }
        [void][IO.Directory]::CreateDirectory($stage)
        foreach ($id in $ids) {
            $source = Join-Path $LegacyStore $id
            $version = Read-ActiveToolVersion $source
            if (-not $version) { continue }
            $payload = Resolve-ToolUpdateDir $LegacyStore $id '0.0.0' ''
            if (-not $payload) { throw "Cannot identify active version for $id." }
            $target = Join-Path $stage "$id\$version"
            Copy-ToolUpdateTree $payload $target
            # The migrated release's original launcher still calls these two files.
            $updater = Join-Path $target 'Standalone-Update.ps1'
            $updateCore = Join-Path $target 'Tool-Updates.ps1'
            if ($StandaloneUpdater -and [IO.File]::Exists($updater) -and [IO.File]::Exists($updateCore)) {
                [IO.File]::Copy($StandaloneUpdater, $updater, $true)
                [IO.File]::Copy((Join-Path $PSScriptRoot 'Tool-Updates.ps1'), $updateCore, $true)
            }
            $saved = Join-Path $target '.hub-python'
            if ([IO.File]::Exists($saved)) {
                $python = Read-InstalledToolPython $payload
                $shared = Join-Path (Get-ToolDataRoot) 'shared-python'
                $runtime = if ($python) { Split-Path -Parent $python }
                $runtimeId = if ($runtime) { Split-Path -Leaf $runtime }
                if ($runtimeId -match '^\d+\.\d+\.\d+-[a-f0-9]{12}$' -and
                    (Split-Path -Parent $runtime) -eq $shared -and [IO.File]::Exists($python)) {
                    $dest = Join-Path $stage "shared-python\$runtimeId"
                    if (-not [IO.Directory]::Exists($dest)) { Copy-ToolUpdateTree $runtime $dest }
                    [IO.File]::WriteAllText($saved, "shared-python\$runtimeId\python.exe")
                } else { [IO.File]::Delete($saved) }
            }
            [IO.File]::WriteAllText((Join-Path $stage "$id\active.txt"), $version)
        }
        [IO.Directory]::Move($stage, $portable)
        return $portable
    } catch {
        Write-Verbose "Portable update migration deferred: $($_.Exception.Message)"
        if ([IO.Directory]::Exists($portable)) { return $portable }
        return $LegacyStore
    } finally {
        foreach ($lock in $locks) { $lock.Dispose() }
        if ([IO.Directory]::Exists($stage) -and (Split-Path -Parent ([IO.Path]::GetFullPath($stage))) -eq [IO.Path]::GetFullPath($Root).TrimEnd('\')) {
            try { [IO.Directory]::Delete($stage, $true) } catch { }
        }
    }
}

function ConvertTo-ToolVersion([string]$Text) {
    if ($Text -match '^(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)$') {
        $version = $null
        if ([version]::TryParse($Text, [ref]$version)) { return $version }
    }
}

function Read-ActiveToolVersion([string]$ToolStore) {
    $pointer = Join-Path $ToolStore 'active.txt'
    if (Test-Path -LiteralPath $pointer -PathType Leaf) {
        return [IO.File]::ReadAllText($pointer).Trim()
    }
}

function Resolve-ToolUpdateDir([string]$Store, [string]$Id, [string]$BundledVersion, [string]$BundledDir) {
    if ($script:ToolReleaseRepos.ContainsKey($Id)) {
        try {
            $toolStore = Join-Path $Store $Id
            $active = Read-ActiveToolVersion $toolStore
            $version = ConvertTo-ToolVersion $active
            $bundled = ConvertTo-ToolVersion $BundledVersion
            if ($version -and $bundled -and $version -gt $bundled) {
                $dir = Join-Path $toolStore $active
                $m = [IO.File]::ReadAllText((Join-Path $dir 'tool.json')) | ConvertFrom-Json
                if ($m.id -ceq $Id -and $m.version -ceq $active) { return $dir }
            }
        } catch { }
    }
    return $BundledDir
}

function Read-ToolReleaseManifest($Asset, [string]$Url) {
    # Hub 會在背景先抓好較新版本的 manifest 放進 $script:ToolManifestCache，這裡直接用，不在主迴圈下載
    if ($script:ToolManifestCache -and $script:ToolManifestCache.ContainsKey($Url)) {
        $cached = $script:ToolManifestCache[$Url]
        if ($cached -is [pscustomobject]) { return $cached }
        return
    }
    $size = [long]$Asset.size
    if ($size -le 0 -or $size -gt $script:MaxToolManifestBytes -or
        $Asset.digest -notmatch '^sha256:([0-9a-f]{64})$') { return }
    $hash = $Matches[1]
    $path = Join-Path ([IO.Path]::GetTempPath()) ('dev-toolbox-' + [guid]::NewGuid().ToString('N') + '.json')
    try {
        Get-ToolReleaseFile @{ url = $Url; size = $size } $path -TimeoutMs 5000
        if ((Get-Item -LiteralPath $path).Length -ne $size -or
            (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $hash) { return }
        [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop
    } catch {
        Write-Verbose "Could not read release metadata from ${Url}: $_"
    } finally {
        Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    }
}

function Get-CompatibleToolPython([string]$Exe, [string]$Id, [string]$Dependencies, [string]$Abi) {
    if (-not $Exe -or -not (Test-Path -LiteralPath $Exe -PathType Leaf)) { return }
    $probe = 'import os, sys, ssl; assert sys.version_info >= (3, 11)'
    if ($Id -eq 'code-flow') { $probe = 'import os, sys, sqlite3, ssl; assert sys.version_info >= (3, 10)' }
    if ($Dependencies) { $probe += '; sys.path.insert(0, os.environ[''TB_PROBE_DEPS''])' }
    if ($Abi) { $probe += '; import sysconfig; assert sys.implementation.cache_tag + ''-'' + sysconfig.get_platform() == os.environ[''TB_PROBE_ABI'']' }
    if ($Id -eq 'hlk-viewer') { $probe += '; import tkinter; tkinter.Tcl()' }
    if ($Id -eq 'key-manager') {
        $probe += '; import webview, bcrypt; from cryptography.hazmat.primitives.asymmetric import ed25519'
        $probe += '; import re; from importlib.metadata import version; assert all(re.fullmatch(r''[0-9]+(?:\.[0-9]+)+'', version(n)) and lo <= tuple(map(int, version(n).split(''.''))) < hi for n,lo,hi in ((''pywebview'',(5,4),(7,0)),(''bcrypt'',(4,2),(6,0)),(''cryptography'',(44,0),(47,0))))'
    }
    $probe += '; print(sys.executable)'
    try {
        $info = New-Object Diagnostics.ProcessStartInfo
        $info.FileName = $Exe
        $info.Arguments = '-E -B -c "' + $probe + '"'
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardError = $true
        $info.RedirectStandardOutput = $true
        $info.WorkingDirectory = Split-Path -Parent $Exe
        if ($Dependencies) { $info.EnvironmentVariables['TB_PROBE_DEPS'] = $Dependencies }
        if ($Abi) { $info.EnvironmentVariables['TB_PROBE_ABI'] = $Abi }
        $process = [Diagnostics.Process]::Start($info)
        try {
            [void]$process.StandardError.ReadToEndAsync()
            $output = $process.StandardOutput.ReadToEndAsync()
            if (-not $process.WaitForExit(3000)) { $process.Kill(); return }
            if ($process.ExitCode -eq 0) {
                $actual = $output.GetAwaiter().GetResult().Trim()
                if ($actual -match '^[A-Za-z]:[\\/]' -and (Test-Path -LiteralPath $actual -PathType Leaf)) { return $actual }
            }
        } finally { $process.Dispose() }
    } catch { return }
}

function Read-InstalledToolPython([string]$ToolDir) {
    $path = Join-Path $ToolDir '.hub-python'
    if (-not [IO.File]::Exists($path)) { return }
    $saved = [IO.File]::ReadAllText($path).Trim()
    if ($saved -match '^shared-python\\\d+\.\d+\.\d+-[a-f0-9]{12}\\python\.exe$') {
        $store = Split-Path -Parent (Split-Path -Parent $ToolDir)
        if ((Split-Path -Leaf $store) -eq 'updates') { return (Join-Path $store $saved) }
    } elseif ([IO.Path]::IsPathRooted($saved)) { return $saved }
}

function Get-ToolDataRoot {
    if (-not [string]::IsNullOrWhiteSpace($env:DEVTOOLBOX_DATA)) { return [IO.Path]::GetFullPath($env:DEVTOOLBOX_DATA.Trim()) }
    return (Join-Path $env:LOCALAPPDATA 'DevToolbox')
}

function Get-SharedPythonCandidates([string]$Store) {
    $root = if ($Store) { Join-Path $Store 'shared-python' } else { Join-Path (Get-ToolDataRoot) 'shared-python' }
    foreach ($dir in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
        if ($dir.Name -notmatch '^\d+\.\d+\.\d+-[a-f0-9]{12}$') { continue }
        $exe = Join-Path $dir.FullName 'python.exe'
        if ([IO.File]::Exists($exe)) { $exe }
    }
}

function Resolve-StandaloneToolPython([string]$ToolDir, [string]$Id) {
    $dependencies = Join-Path $ToolDir 'runtime-deps'
    if (-not [IO.Directory]::Exists($dependencies)) { $dependencies = '' }
    $paths = @((Join-Path $ToolDir 'runtime\python\python.exe'), (Read-InstalledToolPython $ToolDir),
        $env:DEVTOOLBOX_PYTHON, (Join-Path $ToolDir '.venv\Scripts\python.exe'))
    $paths += @(Get-Command py.exe,python.exe -CommandType Application -All -ErrorAction SilentlyContinue |
        Where-Object Source -NotMatch 'WindowsApps' | Select-Object -ExpandProperty Source)
    $paths += @(Get-SharedPythonCandidates)
    foreach ($path in ($paths | Where-Object { $_ } | Select-Object -Unique)) {
        $exe = Get-CompatibleToolPython $path $Id $dependencies
        if ($exe) { return $exe }
    }
}

function Register-SharedToolPython([string]$Payload, [string]$Id, [string]$Store) {
    $runtime = Join-Path $Payload 'runtime\python'
    $exe = Join-Path $runtime 'python.exe'
    if (-not [IO.File]::Exists($exe)) { return }
    $version = & $exe -I -B -c 'import sys; print(''.''.join(map(str,sys.version_info[:3])))'
    if ($LASTEXITCODE -or -not (ConvertTo-ToolVersion $version)) { throw '無法辨識套件內附的 Python。' }
    $dll = Get-Item -LiteralPath (Join-Path $runtime "python$(([version]$version).Major)$(([version]$version).Minor).dll")
    $hash = (Get-FileHash -LiteralPath $dll.FullName -Algorithm SHA256).Hash.Substring(0,12).ToLowerInvariant()
    $portable = $Store -and (Split-Path -Leaf $Store) -eq 'updates'
    $root = if ($portable) { Join-Path $Store 'shared-python' } else { Join-Path (Get-ToolDataRoot) 'shared-python' }
    [void][IO.Directory]::CreateDirectory($root)
    $destination = Join-Path $root "$version-$hash"
    $sharedExe = Join-Path $destination 'python.exe'
    $site = Join-Path $runtime 'Lib\site-packages'
    $deps = Join-Path $Payload 'runtime-deps'
    if ($Id -eq 'key-manager' -and [IO.Directory]::Exists($site)) {
        if ([IO.Directory]::Exists($deps)) { throw 'Key Manager 套件含有重複的相依套件目錄。' }
        [IO.Directory]::Move($site,$deps)
    }
    if ([IO.Directory]::Exists($site)) { throw '共用 Python 套件不可包含全域第三方套件。' }
    if (-not [IO.Directory]::Exists($destination)) {
        try { [IO.Directory]::Move($runtime,$destination) }
        catch { if (-not [IO.File]::Exists($sharedExe)) { throw } }
    }
    if ($Id -ne 'key-manager' -or -not [IO.Directory]::Exists($deps)) { $deps = '' }
    if (-not (Get-CompatibleToolPython $sharedExe $Id $deps)) { throw '共用 Python 無法執行此工具。' }
    if ([IO.Directory]::Exists($runtime)) {
        $resolved = (Resolve-Path -LiteralPath $runtime).ProviderPath
        if ($resolved -ne $runtime -or $resolved -ne (Join-Path ([IO.Path]::GetFullPath($Payload)) 'runtime\python')) { throw '套件的 Python 目錄無法安全移除。' }
        [IO.Directory]::Delete($resolved,$true)
    }
    $reference = if ($portable) { "shared-python\$version-$hash\python.exe" } else { $sharedExe }
    [IO.File]::WriteAllText((Join-Path $Payload '.hub-python'), $reference)
}

function Select-ToolRelease($Tool, [string]$Repo, [string]$HubVersion, $Releases, [scriptblock]$LocalPython) {
    $current = if ($Tool.Version) { ConvertTo-ToolVersion $Tool.Version } else { [version]'0.0.0' }
    $hub = ConvertTo-ToolVersion $HubVersion
    if (-not $current -or ($HubVersion -and -not $hub)) { throw '工具和 Hub 必須使用正式版號（X.Y.Z）才能檢查更新。' }
    $pythonTool = $Tool.Id -in $script:PortablePythonToolIds
    $requiresRuntime = $pythonTool -and
        (-not $Tool.Version -or ($Tool.Dir -and ((Read-InstalledToolPython $Tool.Dir) -or
         (Test-Path -LiteralPath (Join-Path $Tool.Dir 'runtime\python\python.exe') -PathType Leaf))))
    $checkedPython = ''
    $python = $null

    $candidates = foreach ($release in $Releases) {
        if ($release.draft -or $release.prerelease -or $release.tag_name -cnotmatch '^v(.+)$') { continue }
        $version = ConvertTo-ToolVersion $Matches[1]
        if ($version -and $version -gt $current) { @{ version = $version; release = $release } }
    }
    foreach ($candidate in ($candidates | Sort-Object { $_.version } -Descending)) {
        $release = $candidate.release
        $text = $candidate.version.ToString()
        $name = "$($Tool.Id)-$text.zip"
        $liteName = "$($Tool.Id)-$text-lite.zip"
        $baseUrl = "https://github.com/$Repo/releases/download/v$text"
        $manifestName = "$($Tool.Id)-$text.update.json"
        $manifests = @($release.assets | Where-Object { $_.name -ceq $manifestName })
        $packages = @()
        if ($manifests.Count -gt 0) {
            if ($manifests.Count -ne 1 -or $manifests[0].state -ne 'uploaded') { continue }
            $metadata = Read-ToolReleaseManifest $manifests[0] "$baseUrl/$manifestName"
            if ($metadata -isnot [pscustomobject] -or $metadata.version -isnot [string] -or $metadata.version -cne $text -or
                $metadata.file -isnot [string] -or ($metadata.file -cne $name -and
                -not ($pythonTool -and $metadata.file -ceq $liteName -and $metadata.liteFile -ceq $liteName -and $metadata.portable -eq $false))) { continue }
            if ($Tool.Id -ne 'dev-toolbox') {
                if ($metadata.minHub -isnot [string]) { continue }
                $minHub = ConvertTo-ToolVersion $metadata.minHub
                if (-not $minHub -or ($hub -and $minHub -gt $hub)) { continue }
            }
            if ($pythonTool -and $LocalPython -and $metadata.liteFile -is [string] -and $metadata.liteFile -ceq $liteName) {
                $packages += @{ name = $liteName; variant = 'lite' }
            }
            if ($metadata.file -ceq $name -and $metadata.portable -is [bool] -and $metadata.portable) {
                $packages += @{ name = $name; variant = 'portable' }
            } elseif ($metadata.file -ceq $name -and -not $requiresRuntime) {
                $packages += @{ name = $name; variant = 'standard' }
            }
        } elseif ($Tool.Id -eq 'dev-toolbox' -or -not $requiresRuntime) {
            $packages += @{ name = $name; variant = 'legacy' }
        }
        foreach ($package in $packages) {
            $assets = @($release.assets | Where-Object { $_.name -ceq $package.name -and $_.state -eq 'uploaded' })
            if ($assets.Count -ne 1) { continue }
            $asset = $assets[0]
            if ($asset.digest -notmatch '^sha256:([0-9a-f]{64})$') { continue }
            $hash = $Matches[1]
            $size = [long]$asset.size
            if ($size -le 0 -or $size -gt $script:MaxToolZipBytes) { continue }
            if ($package.variant -eq 'legacy' -and $Tool.Id -ne 'dev-toolbox') {
                if ($asset.label -cnotmatch '^min-hub=(.+)$') { continue }
                $minHub = ConvertTo-ToolVersion $Matches[1]
                if (-not $minHub -or ($hub -and $minHub -gt $hub)) { continue }
            }
            if ($package.variant -eq 'lite') {
                $probeId = if ($Tool.Id -eq 'key-manager' -and $metadata.bundledDependencies -is [bool] -and $metadata.bundledDependencies) { 'build-runner' } else { $Tool.Id }
                $abi = ''
                if ($probeId -ne $Tool.Id) {
                    if ($metadata.pythonAbi -isnot [string] -or $metadata.pythonAbi -notmatch '^cpython-\d+-win[-_a-z0-9]+$') { continue }
                    $abi = $metadata.pythonAbi
                }
                $probeKey = "$probeId/$abi"
                if ($checkedPython -cne $probeKey) { $python = & $LocalPython $probeId $abi; $checkedPython = $probeKey }
                if (-not $python) { continue }
            }
            $notes = [string]$release.body
            return [pscustomobject]@{
                version = $text
                # Release 頁面（安裝視窗的「在 GitHub 查看」）；只接受 github.com 的網址
                page = $(if ([string]$release.html_url -match '^https://github\.com/') { [string]$release.html_url } else { '' })
                url = "$baseUrl/$($package.name)"
                sha256 = $hash
                size = $size
                variant = $package.variant
                python = $(if ($package.variant -eq 'lite') { $python })
                bundledDependencies = ($package.variant -eq 'lite' -and $Tool.Id -eq 'key-manager' -and $metadata.bundledDependencies -is [bool] -and $metadata.bundledDependencies)
                pythonAbi = $(if ($package.variant -eq 'lite') { $abi })
                notes = $notes.Substring(0, [Math]::Min($notes.Length, 2000))
            }
        }
    }
}

function Get-ToolRelease($Tool, [string]$HubVersion, [scriptblock]$LocalPython) {
    $repo = $script:ToolReleaseRepos[$Tool.Id]
    if (-not $repo) { throw '這個工具沒有設定公開更新來源。' }
    # Windows PowerShell 5.1 can default to older TLS protocols.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $headers = @{ Accept = 'application/vnd.github+json'; 'X-GitHub-Api-Version' = '2022-11-28' }
    $releases = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases?per_page=100" -Headers $headers -TimeoutSec 12
    return (Select-ToolRelease $Tool $repo $HubVersion $releases -LocalPython $LocalPython)
}

# $Progress（可選，同步 hashtable）：下載時更新 received（已下載位元組），給 Hub 的安裝進度條用
function Get-ToolReleaseFile($Offer, [string]$Path, [int]$TimeoutMs = 120000, $Progress = $null) {
    Add-Type -AssemblyName System.Net.Http
    $client = [Net.Http.HttpClient]::new()
    $timeout = [Threading.CancellationTokenSource]::new($TimeoutMs)
    try {
        # Hub 取消安裝時先設 cancel 再呼叫 abort.Cancel()；這裡先放 abort 再看 cancel，兩邊不會錯過
        if ($Progress) {
            $Progress.abort = $timeout
            if ($Progress.cancel) { throw '已取消。' }
        }
        $response = $client.GetAsync($Offer.url, [Net.Http.HttpCompletionOption]::ResponseHeadersRead, $timeout.Token).GetAwaiter().GetResult()
        try {
            [void]$response.EnsureSuccessStatusCode()
            if ($response.RequestMessage.RequestUri.Scheme -ne 'https') { throw '下載來源必須使用 HTTPS。' }
            $inputStream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
            $outputStream = [IO.File]::Open($Path, [IO.FileMode]::CreateNew)
            try {
                $buffer = [byte[]]::new(65536)
                $total = 0L
                while ($true) {
                    # .NET Framework 的 ReadAsync 等資料時不理會取消和逾時，所以每 0.2 秒自己看一次；跳出後 Dispose 會中斷連線
                    $read = $inputStream.ReadAsync($buffer, 0, $buffer.Length, $timeout.Token)
                    while (-not $read.IsCompleted) {
                        if ($timeout.IsCancellationRequested) { throw '下載已取消或逾時。' }
                        [void]([IAsyncResult]$read).AsyncWaitHandle.WaitOne(200)
                    }
                    $count = $read.GetAwaiter().GetResult()
                    if ($count -le 0) { break }
                    $total += $count
                    if ($total -gt $Offer.size) { throw '下載檔案大小與 Release 不符。' }
                    $outputStream.Write($buffer, 0, $count)
                    if ($Progress) { $Progress.received = $total }
                }
            } finally { $outputStream.Dispose() }
        } finally { $response.Dispose() }
    } finally { $timeout.Dispose(); $client.Dispose() }
}

function Resolve-ToolPackagePath([string]$Root, [string]$RelativePath) {
    $relative = $RelativePath.Replace('\', '/').TrimEnd('/')
    foreach ($part in $relative.Split('/')) {
        if (-not $part -or $part -match '[<>:"|?*\x00-\x1f]|[. ]$|^\.(?:git|venv)$|^(?:con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³])(?:\.|$)') {
            throw "更新套件包含無效路徑：$RelativePath"
        }
    }
    return (Join-Path $Root $relative)
}

function Expand-ToolRelease([string]$Zip, [string]$Destination, [string]$Id, [string]$Version, $Progress = $null) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [void][IO.Directory]::CreateDirectory($Destination)
    $archive = [IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        $total = 0L
        if ($archive.Entries.Count -gt 10000) { throw '更新套件包含過多檔案。' }
        foreach ($entry in $archive.Entries) {
            if ($Progress -and $Progress.cancel) { throw '已取消。' }
            $path = Resolve-ToolPackagePath $Destination $entry.FullName
            if (($entry.ExternalAttributes -shr 16 -band 0xF000) -eq 0xA000) { throw '更新套件包含符號連結。' }
            $total += $entry.Length
            if ($total -gt 500MB) { throw '更新套件解壓後超過 500 MB。' }
            # Windows PowerShell 5.1 can still use the legacy Win32 path limit.
            $path = [IO.Path]::GetFullPath($path)
            if ($path.Length -ge 248 -and $env:OS -eq 'Windows_NT' -and -not $path.StartsWith('\\?\')) {
                $path = if ($path.StartsWith('\\')) { '\\?\UNC\' + $path.Substring(2) } else { '\\?\' + $path }
            }
            if ($entry.FullName -match '[/\\]$') {
                [void][IO.Directory]::CreateDirectory($path)
                continue
            }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            try {
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $path)
            } catch {
                throw "無法解壓套件檔案 $($entry.FullName)：$($_.Exception.GetBaseException().Message)"
            }
        }
    } finally { $archive.Dispose() }

    $m = [IO.File]::ReadAllText((Join-Path $Destination 'tool.json')) | ConvertFrom-Json
    $kind = if ($Id -eq 'dev-toolbox') { 'hub' } else { 'tool' }
    if ($m.id -cne $Id -or $m.version -cne $Version -or $m.kind -cne $kind -or $m.specVersion -ne 1 -or
        $m.runtime.kind -notin @('powershell', 'python', 'exe') -or -not ($m.web -or $m.cli)) {
        throw '更新套件的 tool.json 與工具或版本不符。'
    }
    foreach ($mode in @($m.web, $m.cli)) {
        if (-not $mode) { continue }
        $entryPath = Resolve-ToolPackagePath $Destination ([string]$mode.entry)
        if (-not (Test-Path -LiteralPath $entryPath -PathType Leaf)) { throw "更新套件缺少入口：$($mode.entry)" }
    }
    if ($kind -eq 'hub') {
        foreach ($file in @('hub/Hub-Web.ps1', 'hub/hub.ps1', 'hub/Tool-Updates.ps1', 'hub/ui/index.html', 'hub/ui/app.js', 'ui-kit/cli-kit.ps1', 'ui-kit/ui-kit.css')) {
            if (-not (Test-Path -LiteralPath (Join-Path $Destination $file) -PathType Leaf)) { throw "Hub 套件缺少 $file" }
        }
    }
}

# 寫到磁碟才回來，之後斷電也不會變成空檔
function Write-FlushedText([string]$Path, [string]$Text) {
    $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes($Text)
    $file = [IO.File]::Create($Path)
    try { $file.Write($bytes, 0, $bytes.Length); $file.Flush($true) } finally { $file.Dispose() }
}

function Write-ActiveToolVersion([string]$ToolStore, [string]$Version, [string]$Stage) {
    $pointer = Join-Path $ToolStore 'active.txt'
    if (-not $Version) { [IO.File]::Delete($pointer); return }
    $pending = Join-Path $Stage 'active.txt'
    Write-FlushedText $pending $Version
    if ([IO.File]::Exists($pointer)) {
        [IO.File]::Replace($pending, $pointer, (Join-Path $Stage 'previous-active.txt'))
    } else { [IO.File]::Move($pending, $pointer) }
}

# 更新失敗時把版本指標改回 $Version。不擲例外：回傳空字串，或改不回去的原因，讓呼叫端把其他步驟做完。
# 先比對內容，因為置換到一半失敗時，指標也可能已經不見
function Restore-ActiveToolVersion([string]$ToolStore, [string]$Version, [string]$Stage) {
    for ($try = 1; ; $try++) {
        try {
            if ([string](Read-ActiveToolVersion $ToolStore) -ceq $Version) { return '' }
            try { Write-ActiveToolVersion $ToolStore $Version $Stage }
            catch {
                if (-not $Version) { throw }
                [IO.File]::WriteAllText((Join-Path $ToolStore 'active.txt'), $Version)   # 暫存資料夾不能用時直接寫
            }
            return ''
        } catch {
            if ($try -ge 10) { return "版本指標改不回去（$(Join-Path $ToolStore 'active.txt')）：$($_.Exception.Message)" }
            Start-Sleep -Milliseconds 300
        }
    }
}

# ---------------- 安裝到一半中斷（程式被結束、斷電）的復原 ----------------
# 替換檔案之前先寫 previous.txt：原本的版本、要換成的版本、原本的 pinned.txt、原本實際使用的版本，一行一個
#（空的版本是內附版或尚未安裝；第四行連內附版的版號也會寫）。
# 新版確認能用、或已經改回原本的版本後刪除；還留著就代表上次沒有做完，由 Repair-ToolStore 改回去。
function Write-UpdateJournal([string]$ToolStore, [string]$From, [string]$To, [string]$Current) {
    $pinned = Join-Path $ToolStore 'pinned.txt'
    $held = if ([IO.File]::Exists($pinned)) { [IO.File]::ReadAllText($pinned).Trim() } else { '' }
    Write-FlushedText (Join-Path $ToolStore 'previous.txt') "$From`n$To`n$held`n$(if ($From) { $From } else { $Current })`n"
}

function Remove-UpdateJournal([string]$ToolStore) {
    for ($try = 1; $try -le 10; $try++) {
        try { [IO.File]::Delete((Join-Path $ToolStore 'previous.txt')); return } catch { Start-Sleep -Milliseconds 300 }
    }
}

function Test-ToolVersionDir([string]$Directory, [string]$Id, [string]$Version) {
    try {
        $m = [IO.File]::ReadAllText((Join-Path $Directory 'tool.json')) | ConvertFrom-Json
        if ($m.id -cne $Id -or $m.version -cne $Version) { return $false }
        foreach ($mode in @($m.web, $m.cli)) {
            if ($mode -and -not [IO.File]::Exists((Join-Path $Directory ([string]$mode.entry)))) { return $false }
        }
        return $true
    } catch { return $false }
}

# 資料格式升級過、舊版打不開的界線：用過這一版以後的版本，就不能再用更早的版本
$script:ToolDataFloor = @{
    'kvm-scope' = @{ version = '0.8.0'; reason = '0.8.0 升級了記憶資料庫，更早的版本打不開升級後的資料，所以不能退回。' }
}
function Test-BelowDataFloor([string]$Id, [string]$Version) {
    $floor = $script:ToolDataFloor[$Id]
    $number = ConvertTo-ToolVersion $Version
    return [bool]($floor -and $number -and $number -lt [version]$floor.version)
}

# 呼叫前要先取得 update.lock。回傳 @{ version = 改用的版本（沒有改就是 $null；空字串是改回內附版或尚未安裝）;
# upgraded = 更新中斷但留在新版; leftovers = 可以刪除的暫存資料夾; unknown = 認不出內容、保留下來的暫存資料夾 }
function Repair-ToolStore([string]$ToolStore, [string]$Id) {
    $result = @{ version = $null; upgraded = $false; leftovers = @(); unknown = @() }
    $journalPath = Join-Path $ToolStore 'previous.txt'
    $journal = $null
    if ([IO.File]::Exists($journalPath)) {
        $lines = [IO.File]::ReadAllText($journalPath) -split "`n"
        # 內容不完整代表寫到一半就中斷，那時還沒開始替換
        if ($lines.Count -ge 5) { $journal = @{ From = $lines[0]; To = $lines[1]; Held = $lines[2]; Current = $lines[3] } }
    }
    $moved = $true
    foreach ($stage in @(Get-ChildItem -LiteralPath $ToolStore -Directory -Force | Where-Object { $_.Name -cmatch '^\.stage-[0-9a-f]{8}$' -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) })) {
        # stale 是被換下來的同一版：新的沒有放好、不完整，或還沒確認能用時，搬回去。
        # 搬不動就留著，下次再試；認不出是哪一版的也留著，因為可能是唯一的一份
        $stale = Join-Path $stage.FullName 'stale'
        try {
            if ([IO.Directory]::Exists($stale) -and @(Get-ChildItem -LiteralPath $stale -Force).Count) {
                $version = try { [string]([IO.File]::ReadAllText((Join-Path $stale 'tool.json')) | ConvertFrom-Json).version } catch { '' }
                if (-not (ConvertTo-ToolVersion $version) -or -not (Test-ToolVersionDir $stale $Id $version)) {
                    $result.unknown += $stage.FullName
                    continue
                }
                $destination = Join-Path $ToolStore $version
                if ([IO.Directory]::Exists($destination) -and (($journal -and $journal.To -ceq $version) -or -not (Test-ToolVersionDir $destination $Id $version))) {
                    [IO.Directory]::Move($destination, (Join-Path $stage.FullName ('failed-' + [guid]::NewGuid().ToString('N').Substring(0, 8))))
                }
                if (-not [IO.Directory]::Exists($destination)) { [IO.Directory]::Move($stale, $destination) }
            }
            $result.leftovers += $stage.FullName
        } catch { $moved = $false }
    }
    $active = "$(Read-ActiveToolVersion $ToolStore)"
    $pointerEmpty = -not $active -and [IO.File]::Exists((Join-Path $ToolStore 'active.txt'))
    $target = $null
    $restoreHeld = $journal -and $active -cne $journal.To
    if ($journal -and ($active -ceq $journal.To -or ($active -and -not (ConvertTo-ToolVersion $active)) -or $pointerEmpty) -and
        (-not $journal.From -or (Test-ToolVersionDir (Join-Path $ToolStore $journal.From) $Id $journal.From))) {
        if ((Test-BelowDataFloor $Id $journal.Current) -and $journal.To -and -not (Test-BelowDataFloor $Id $journal.To) -and
            (Test-ToolVersionDir (Join-Path $ToolStore $journal.To) $Id $journal.To)) {
            # 新版可能已經啟動過並升級資料，改回去會打不開，所以留在新版
            $target = $journal.To
            $restoreHeld = $false
            $result.upgraded = $true
            $result.version = $target
        } else {
            $target = $journal.From
            $restoreHeld = $true
        }
    }
    elseif ([IO.File]::Exists((Join-Path $ToolStore 'active.txt')) -and -not ((ConvertTo-ToolVersion $active) -and (Test-ToolVersionDir (Join-Path $ToolStore $active) $Id $active))) {
        # 指標壞掉又不知道原本的版本：先用使用者指定的版本，沒有才用最新的完整版本，不要變成沒有安裝
        $target = Get-ChildItem -LiteralPath $ToolStore -Directory | Where-Object { (ConvertTo-ToolVersion $_.Name) -and (Test-ToolVersionDir $_.FullName $Id $_.Name) } |
            Sort-Object { ConvertTo-ToolVersion $_.Name } -Descending | Select-Object -First 1 -ExpandProperty Name
        $pinned = Join-Path $ToolStore 'pinned.txt'
        $held = if ($journal) { $journal.Held } elseif ([IO.File]::Exists($pinned)) { [IO.File]::ReadAllText($pinned).Trim() } else { '' }
        if ((ConvertTo-ToolVersion $held) -and (Test-ToolVersionDir (Join-Path $ToolStore $held) $Id $held) -and
            (-not (Test-BelowDataFloor $Id $held) -or (Test-BelowDataFloor $Id $target))) { $target = $held }
    }
    if ($null -ne $target -and $target -cne $active) {
        $stage = Join-Path $ToolStore ('.stage-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        [void][IO.Directory]::CreateDirectory($stage)
        try { Write-ActiveToolVersion $ToolStore $target $stage } finally { [IO.Directory]::Delete($stage, $true) }
        $result.version = $target
    }
    if ($restoreHeld) {
        if ($journal.Held) { Write-FlushedText (Join-Path $ToolStore 'pinned.txt') $journal.Held } else { [IO.File]::Delete((Join-Path $ToolStore 'pinned.txt')) }
    }
    if ($moved) { Remove-UpdateJournal $ToolStore }   # 還有備份搬不回去時留著紀錄，下次才知道要換回哪一份
    return $result
}

# 啟動時呼叫。正在安裝（拿不到 update.lock）就不動；復原失敗時紀錄還在，下次啟動再試
function Restore-InterruptedUpdate([string]$Store, [string]$Id) {
    $toolStore = Join-Path $Store $Id
    $nothing = @{ version = $null; upgraded = $false; leftovers = @(); unknown = @() }
    if (-not [IO.Directory]::Exists($toolStore)) { return $nothing }
    $lock = $null
    try {
        $lock = [IO.File]::Open((Join-Path $toolStore 'update.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
        return (Repair-ToolStore $toolStore $Id)
    } catch { return $nothing } finally { if ($lock) { $lock.Dispose() } }
}

# 剛結束的程序可能還占用檔案幾秒，搬不動時再試
function Move-ToolDirectory([string]$From, [string]$To) {
    for ($try = 1; ; $try++) {
        try { [IO.Directory]::Move($From, $To); return }
        catch { if ($try -ge 10) { throw }; Start-Sleep -Milliseconds 300 }
    }
}

function Install-ToolRelease([string]$Store, $Tool, $Offer, [scriptblock]$BeforeSwitch, [scriptblock]$AfterSwitch, [scriptblock]$Recover, [switch]$SharePython, [switch]$Standalone, [switch]$AnyVersion) {
    # AnyVersion：使用者自己選的版本，可以比目前舊（Hub 的「選版本安裝」）
    $version = ConvertTo-ToolVersion $Offer.version
    if (-not $script:ToolReleaseRepos.ContainsKey($Tool.Id) -or -not $version -or (-not $AnyVersion -and $version -le (ConvertTo-ToolVersion $Tool.Version))) {
        throw '找不到可安裝的新版。'
    }
    $probeId = if ($Offer.bundledDependencies) { 'build-runner' } else { $Tool.Id }
    if ($Offer.variant -eq 'lite' -and -not (Get-CompatibleToolPython $Offer.python $probeId '' $Offer.pythonAbi)) {
        throw '本機 Python 已不符合輕量版需求，請重新檢查安裝套件。'
    }
    $toolStore = Join-Path $Store $Tool.Id
    [void][IO.Directory]::CreateDirectory($toolStore)
    $lock = [IO.File]::Open((Join-Path $toolStore 'update.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    $stage = Join-Path $toolStore ('.stage-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $keepStage = $false
    try {
        foreach ($leftover in (Repair-ToolStore $toolStore $Tool.Id).leftovers) { try { [IO.Directory]::Delete($leftover, $true) } catch { } }
        $previous = Read-ActiveToolVersion $toolStore
        if (-not $AnyVersion -and $previous -and (ConvertTo-ToolVersion $previous) -ge $version) { throw '這個工具已更新，請重新檢查版本。' }
        [void][IO.Directory]::CreateDirectory($stage)
        $zip = Join-Path $stage 'release.zip'
        $payload = Join-Path $stage 'payload'
        # Hub 會先在背景下載並驗證（preparedZip），這裡只搬進暫存區；沒有時照舊直接下載
        if ($Offer.preparedZip -and [IO.File]::Exists([string]$Offer.preparedZip)) { [IO.File]::Move([string]$Offer.preparedZip, $zip) }
        else { Get-ToolReleaseFile $Offer $zip }
        if ((Get-Item -LiteralPath $zip).Length -ne $Offer.size -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $Offer.sha256) {
            throw '下載檔案大小或 SHA-256 與 Release 不符。'
        }
        Expand-ToolRelease $zip $payload $Tool.Id $Offer.version $Offer.progress
        if (Test-Path -LiteralPath (Join-Path $payload '.hub-python')) { throw '套件包含保留的 Python 設定檔。' }
        $bundledPython = Join-Path $payload 'runtime\python\python.exe'
        if ($Offer.variant -eq 'lite') {
            if (Test-Path -LiteralPath $bundledPython) { throw '輕量版套件不應包含 Python。' }
            $deps = Join-Path $payload 'runtime-deps'
            if ($Offer.bundledDependencies -and (-not [IO.Directory]::Exists($deps) -or -not (Get-CompatibleToolPython $Offer.python $Tool.Id $deps $Offer.pythonAbi))) {
                throw '輕量版的相依套件無法在選用的 Python 執行。'
            }
            $reference = $Offer.python
            if ((Split-Path -Leaf $Store) -eq 'updates') {
                $prefix = [IO.Path]::GetFullPath($Store).TrimEnd('\') + '\'
                if ($reference.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                    $reference = $reference.Substring($prefix.Length)
                } elseif (-not ($Standalone -and $Tool.Id -eq 'code-flow')) {
                    throw '可攜版輕量套件需要此更新目錄內的共用 Python。'
                }
            }
            [IO.File]::WriteAllText((Join-Path $payload '.hub-python'), $reference)
        } elseif ($Tool.Id -in $script:PortablePythonToolIds -and
            (-not $Tool.Version -or ($Tool.Dir -and (Test-Path -LiteralPath (Join-Path $Tool.Dir 'runtime\python\python.exe') -PathType Leaf))) -and
            -not (Test-Path -LiteralPath $bundledPython -PathType Leaf)) {
            throw '安裝套件缺少附帶的 Python。'
        }
        if ($SharePython -and $Tool.Id -in $script:PortablePythonToolIds) {
            Register-SharedToolPython $payload $Tool.Id $Store
        }

        $destination = Join-Path $toolStore $Offer.version
        $stale = Join-Path $stage 'stale'
        $moved = $false
        $replaced = $false
        Write-UpdateJournal $toolStore $previous $Offer.version $Tool.Version
        try {
            & $BeforeSwitch
            # A previous interrupted update may have prepared this version without activating it.
            if ([IO.Directory]::Exists($destination)) {
                [IO.Directory]::Move($destination, $stale)
                $replaced = $true
            }
            [IO.Directory]::Move($payload, $destination)
            $moved = $true
            Write-ActiveToolVersion $toolStore $Offer.version $stage
            & $AfterSwitch
        } catch {
            $failure = $_
            $pointerError = Restore-ActiveToolVersion $toolStore $previous $stage
            if ($moved) {
                try { Move-ToolDirectory $destination (Join-Path $stage 'failed') } catch { }
            }
            $lost = if ($pointerError) { " $pointerError" } else { '' }
            $kept = $false
            if ($replaced) {
                # 這個版本原本就在本機：搬回去才重新啟動。搬不回去時暫存資料夾要留著，裡面是唯一的一份
                try { Move-ToolDirectory $stale $destination } catch {
                    $keepStage = $true
                    $kept = $true
                    $lost += " 原本的 v$($Offer.version) 搬不回去，已保留在 ${stale}：$($_.Exception.Message)"
                }
            }
            if (-not $pointerError -and -not $kept) { Remove-UpdateJournal $toolStore }   # 還沒復原完的，下次啟動再試
            # 目前版本就是搬不回去的那一份時，沒有可以重新啟動的版本
            if (-not $kept -or $previous -cne $Offer.version) {
                try { & $Recover $pointerError } catch {
                    throw "$($failure.Exception.Message)$lost 舊版已保留，但重新啟動失敗：$($_.Exception.Message)"
                }
            }
            if ($lost) { throw "$($failure.Exception.Message)$lost" }
            throw $failure
        }
        Remove-UpdateJournal $toolStore
        return [pscustomobject]@{ version = $Offer.version }
    } finally {
        try {
            if (-not $keepStage -and [IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
        } catch { }
        $lock.Dispose()
    }
}
