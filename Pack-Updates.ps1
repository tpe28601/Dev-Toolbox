param(
    [ValidateSet('all', 'dev-toolbox', 'agents-cfg-manager', 'build-runner', 'code-flow', 'git-ref-manager', 'hlk-viewer', 'key-manager', 'kvm-scope', 'script-editor', 'swb-list')]
    [string]$Package = 'all',
    [string]$Ref = 'HEAD',
    [string]$OutputDir = (Join-Path $PSScriptRoot 'dist\updates'),
    [string]$MinHub = '0.4.0',
    [string]$PythonHome,
    [string]$Wheelhouse,
    [switch]$WorkingTree,
    [switch]$LiteOnly
)

$ErrorActionPreference = 'Stop'
# tool.json is UTF-8. Without this, git output is decoded with the console code page (Big5 on zh-TW Windows).
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
. (Join-Path $PSScriptRoot 'hub\Tool-Updates.ps1')
if (-not (ConvertTo-ToolVersion $MinHub)) { throw 'MinHub must be a version in X.Y.Z format' }
if ($WorkingTree -and $Ref -ne 'HEAD') { throw 'WorkingTree cannot be combined with a tag or commit.' }

# Explicit paths keep local files and unrelated tools out of release assets.
$packages = [ordered]@{
    'dev-toolbox' = @{
        dir = '.'
        files = @('Open-Web.bat', 'Run-Hub.bat', 'hub/Hub-Web.ps1', 'hub/hub.ps1', 'hub/Hub-Installation.ps1', 'hub/Tool-Updates.ps1', 'hub/Tool-Library.ps1', 'hub/Tool-Cleanup.ps1', 'hub/ui',
            'ui-kit/cli-kit.ps1', 'ui-kit/ui-kit.css', 'ui-kit/tb-theme.js', 'ui-kit/tb-icons.js', 'ui-kit/tb-kit.js', 'ui-kit/tb-dirpicker.js',
            'ui-kit/demo', 'ui-kit/Standalone-Update.ps1')
    }
    'agents-cfg-manager' = @{
        dir = 'tools/Agents-Cfg-Manager'
        files = @('Agents-Cfg-Manager.ps1', 'Agents-Cfg-Manager-Web.ps1', 'CfgCore.ps1', 'cli-kit.ps1',
            'Run-Agents-Cfg-Manager.bat', 'Run-Agents-Cfg-Manager-Web.bat', 'ui')
    }
    'kvm-scope' = @{
        dir = 'tools/KVM-Scope'
        python = $true
        # Explicit paths only: the old Bios-Automation.zip, tests and __pycache__ stay out of the package.
        files = @('Run-CLI.bat', 'Run-MCP.bat', 'Run-Service.bat', 'Run-Soak.bat', 'Run-Web.bat', 'find-python.bat',
            'mcp_server.py', 'standalone_update.py', 'VENDOR-LICENSES.md', 'kvm_scope', 'knowledge', 'skills',
            'docs/mcp-setup.md', 'docs/ch9329-baud.md', 'tools/ch9329_baud.py', 'tools/setup_ocr.py',
            'tools/soak_loopback.py', 'tools/video_probe.py', 'ui', 'vendor')
    }
    'build-runner' = @{
        dir = 'tools/Build-Runner'
        python = $true
        files = @('Run-CLI.bat', 'Run-Web.bat', 'mcp_server.py', 'standalone_update.py', 'build_runner', 'examples', 'ui')
    }
    'code-flow' = @{
        dir = 'tools/Code-Flow'
        python = $true
        files = @('Run-CLI.bat', 'Run-Web.bat', 'Run-MCP.bat', 'find-python.bat', 'mcp_server.py',
            'standalone_update.py', 'code_flow', 'rules/edk2.json', 'ui')
    }
    'git-ref-manager' = @{
        dir = 'tools/Git-Ref-Manager'
        files = @('Git-Ref-Manager.ps1', 'Git-Ref-Manager-Web.ps1', 'GitRefCore.ps1', 'cli-kit.ps1',
            'Run-Git-Ref-Manager.bat', 'Run-Git-Ref-Manager-Web.bat', 'ui')
    }
    'hlk-viewer' = @{
        dir = 'tools/HLK-Viewer'
        python = $true
        files = @('Run-HLK-Viewer.bat', 'HLK-Web.ps1', 'Launch-HLK.ps1', 'cli-kit.ps1', 'hlk_viewer.pyw', 'hlk_core.py',
            'hlk_web.py', 'hlk_wtl.py', 'hlk_xlsx.py', 'standalone_update.py', 'ui')
    }
    'key-manager' = @{
        dir = 'tools/Key-Manager'
        python = $true
        files = @('run_windows.bat', 'web_server.py', 'pyproject.toml', 'THIRD_PARTY_NOTICES.md', 'src/key_manager')
    }
    'swb-list' = @{
        dir = 'tools/SWB-List'
        python = $true
        files = @('Run-CLI.bat', 'Run-Web.bat', 'find-python.bat', 'swb_cli.py', 'swb_core.py', 'swb_pack.py', 'swb_web.py',
            'standalone_update.py', 'core.js', 'dl_tpl.js', 'list.css', 'extension', 'ui')
    }
    'script-editor' = @{
        dir = 'tools/Script-Editor'
        python = $true
        files = @('Run-Script-Editor.bat', 'Launch-SE.ps1', 'Script-Web.ps1', 'se_web.py', 'se_core.py',
            'se_pack.py', 'standalone_update.py', 'blocks', 'examples', 'ui')
    }
}

function Add-PythonRuntime([string]$Destination, [string]$Id) {
    if (-not $PythonHome) { throw "Use -PythonHome with a complete Windows CPython 3.11+ installation for $Id." }
    $source = (Resolve-Path -LiteralPath $PythonHome).ProviderPath
    $builder = Join-Path $source 'python.exe'
    if (-not (Test-Path -LiteralPath $builder -PathType Leaf)) { throw 'PythonHome must contain python.exe.' }
    $runtime = Join-Path $Destination 'runtime\python'
    [void][IO.Directory]::CreateDirectory($runtime)
    foreach ($file in @(Get-ChildItem -LiteralPath $source -File | Where-Object { $_.Extension -eq '.dll' -or $_.Name -in 'python.exe','pythonw.exe','LICENSE.txt' })) {
        Copy-Item -LiteralPath $file.FullName -Destination $runtime
    }
    foreach ($name in 'DLLs','Lib','tcl') {
        $dir = Join-Path $source $name
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) { throw "PythonHome is missing $name." }
        $target = Join-Path $runtime $name
        [void][IO.Directory]::CreateDirectory($target)
        $skip = @('site-packages', '__pycache__', 'test', 'tests', 'idlelib')
        # KVM Scope creates its OCR environment with venv, which needs ensurepip.
        if ($Id -ne 'kvm-scope') { $skip += 'ensurepip' }
        & robocopy.exe $dir $target /E /XJ /XD @skip /XF '*.pyc' /NFL /NDL /NJH /NJS /NP | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "Could not copy Python $name." }
    }
    $python = Join-Path $runtime 'python.exe'
    & $python -I -B -c 'import sys, ssl, tkinter; assert sys.version_info >= (3, 11); tkinter.Tcl()'
    if ($LASTEXITCODE -ne 0) { throw 'Bundled Python failed its runtime check.' }
    if ($Id -eq 'key-manager') {
        if (-not $Wheelhouse) { throw 'Use -Wheelhouse with the Windows wheels for Key Manager and its dependencies.' }
        $wheels = (Resolve-Path -LiteralPath $Wheelhouse).ProviderPath
        $site = Join-Path $runtime 'Lib\site-packages'
        $project = [IO.File]::ReadAllText((Join-Path $Destination 'pyproject.toml'))
        if ($project -notmatch '(?ms)^dependencies\s*=\s*\[(.*?)\]') { throw 'Could not read Key Manager dependencies.' }
        $dependencies = @([regex]::Matches($Matches[1], '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
        if (-not $dependencies.Count) { throw 'Key Manager has no declared dependencies.' }
        & $builder -I -m pip install --no-index --only-binary=:all: --no-compile --find-links $wheels --target $site @dependencies
        if ($LASTEXITCODE -ne 0) { throw 'Could not install Key Manager dependencies from the wheelhouse.' }
        & $python -I -B -c 'import webview, bcrypt, cryptography'
        if ($LASTEXITCODE -ne 0) { throw 'Bundled Key Manager dependencies failed their import check.' }
    }
}

$output = [IO.Path]::GetFullPath($OutputDir)
[void][IO.Directory]::CreateDirectory($output)
$selected = if ($Package -eq 'all') { $packages.Keys } else { $Package }
foreach ($id in $selected) {
    $config = $packages[$id]
    $repo = Join-Path $PSScriptRoot $config.dir
    if ($WorkingTree) {
        $commit = 'working-tree'
        $manifestJson = [IO.File]::ReadAllText((Join-Path $repo 'tool.json'))
    } else {
        $commit = & git -C $repo rev-parse --verify --end-of-options "$Ref^{commit}"
        if ($LASTEXITCODE -ne 0) { throw "Cannot resolve $Ref in $repo" }
        $manifestJson = & git -C $repo show "${commit}:tool.json"
        if ($LASTEXITCODE -ne 0) { throw "Missing tool.json in $id at $Ref" }
    }
    $manifest = ($manifestJson -join "`n") | ConvertFrom-Json
    $version = [string]$manifest.version
    if ($manifest.id -cne $id -or -not (ConvertTo-ToolVersion $version)) {
        throw "Invalid package ID or version in $repo at $Ref"
    }
    if ($Ref -match '^v[0-9]' -and $Ref -cne "v$version") { throw "Tag $Ref does not match tool.json ($version)" }

    $files = @('tool.json') + $config.files
    if ($id -ne 'script-editor') { $files += 'LICENSE' }
    if ($id -ne 'dev-toolbox') {
        $ui = if ($manifest.uiKitTarget) { $manifest.uiKitTarget } else { 'ui' }
        $files += @('Standalone-Update.ps1', 'Tool-Updates.ps1', "$ui/tb-standalone-update.js")
        if ($id -eq 'key-manager') { $files += 'src/key_manager/web/standalone_update.py' }
    }
    $zipName = "$id-$version.zip"
    $zip = Join-Path $output $zipName
    $metadataPath = Join-Path $output "$id-$version.update.json"
    $liteName = "$id-$version-lite.zip"
    $staging = Join-Path $output ('.verify-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($staging)
    try {
        $candidate = Join-Path $staging 'package.zip'
        if ($WorkingTree) {
            # Local preview only. Production packages come from exact Git refs.
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $preview = Join-Path $staging 'preview'
            [void][IO.Directory]::CreateDirectory($preview)
            $previewFiles = $files | Select-Object -Unique
            if ($id -eq 'code-flow') {
                $previewFiles = & git -C $repo ls-files --full-name -- @files
                if ($LASTEXITCODE -ne 0) { throw "Could not list tracked files for $id" }
            }
            foreach ($relative in $previewFiles) {
                $source = Join-Path $repo $relative
                $target = Join-Path $preview $relative
                $item = Get-Item -LiteralPath $source
                if ($id -eq 'code-flow' -and ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
                    throw "Invalid working tree path: $id / $relative"
                }
                [void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
                if ($item.PSIsContainer) {
                    [void][IO.Directory]::CreateDirectory($target)
                    & robocopy.exe $source $target /E /XJ /XD __pycache__ .pytest_cache .git .venv /XF '*.pyc' /NFL /NDL /NJH /NJS /NP | Out-Null
                    if ($LASTEXITCODE -ge 8) { throw "Could not copy $relative" }
                    $global:LASTEXITCODE = 0
                } else { Copy-Item -LiteralPath $source -Destination $target }
            }
            [IO.Compression.ZipFile]::CreateFromDirectory($preview, $candidate, [IO.Compression.CompressionLevel]::Optimal, $false)
        } else {
            & git -C $repo archive --format=zip "--output=$candidate" $commit -- @files
            if ($LASTEXITCODE -ne 0) { throw "Could not archive $id at $Ref" }
        }
        if ((Get-Item -LiteralPath $candidate).Length -gt $script:MaxToolZipBytes) { throw "ZIP exceeds update size limit: $id" }
        $expanded = Join-Path $staging 'contents'
        Expand-ToolRelease $candidate $expanded $id $version
        foreach ($path in $files) {
            if (-not (Test-Path -LiteralPath (Join-Path $expanded $path))) { throw "Missing package path: $id / $path" }
        }
        $metadata = [ordered]@{ version = $version; file = $zipName }
        if ($id -ne 'dev-toolbox') {
            $metadata['minHub'] = if ($id -eq 'code-flow' -and [version]$MinHub -lt [version]'0.5.6') { '0.5.6' } else { $MinHub }
        }
        if ($config.python) {
            $metadata['liteFile'] = $liteName
            $metadata['portable'] = -not $LiteOnly
            if ($LiteOnly) {
                $metadata.file = $liteName
                $zip = Join-Path $output $liteName
                if (Test-Path -LiteralPath (Join-Path $output $zipName)) { throw 'Use a separate output directory for a lite-only build.' }
            } else {
                $liteCandidate = Join-Path $staging 'lite.zip'
                [IO.File]::Copy($candidate, $liteCandidate)
                Add-PythonRuntime $expanded $id
                if ($id -eq 'key-manager') {
                    $deps = Join-Path $expanded 'runtime\python\Lib\site-packages'
                    $liteRoot = Join-Path $staging 'lite'
                    Expand-ToolRelease $liteCandidate $liteRoot $id $version
                    Copy-Item -LiteralPath $deps -Destination (Join-Path $liteRoot 'runtime-deps') -Recurse
                    [IO.File]::Delete($liteCandidate)
                    [IO.Compression.ZipFile]::CreateFromDirectory($liteRoot, $liteCandidate, [IO.Compression.CompressionLevel]::Optimal, $false)
                    Expand-ToolRelease $liteCandidate (Join-Path $staging 'lite-verified') $id $version
                    $metadata['bundledDependencies'] = $true
                    $metadata['pythonAbi'] = & (Join-Path $expanded 'runtime\python\python.exe') -I -B -c 'import sys, sysconfig; print(sys.implementation.cache_tag + ''-'' + sysconfig.get_platform())'
                    if ($LASTEXITCODE -or $metadata.pythonAbi -notmatch '^cpython-\d+-win[-_a-z0-9]+$') { throw 'Could not identify Key Manager wheel ABI.' }
                }
                [IO.File]::Delete($candidate)
                [IO.Compression.ZipFile]::CreateFromDirectory($expanded, $candidate, [IO.Compression.CompressionLevel]::Optimal, $false)
                if ((Get-Item -LiteralPath $candidate).Length -gt $script:MaxToolZipBytes) { throw "ZIP exceeds update size limit: $id" }
                Expand-ToolRelease $candidate (Join-Path $staging 'verified') $id $version
                $liteOutput = Join-Path $output $liteName
                [IO.File]::Copy($liteCandidate, $liteOutput, $true)
                Write-Host $liteOutput
            }
        }
        [IO.File]::Copy($candidate, $zip, $true)
        [IO.File]::WriteAllText($metadataPath, ($metadata | ConvertTo-Json) + "`n")
        $sourceLabel = if ($WorkingTree) { 'working tree preview' } else { $commit.Substring(0, 8) }
        Write-Host "$zip  (v$version, $sourceLabel)"
        Write-Host $metadataPath
    } finally {
        $resolved = (Resolve-Path -LiteralPath $staging).ProviderPath
        if ($resolved -eq $staging -and (Split-Path -Parent $resolved) -eq $output) {
            Remove-Item -LiteralPath $resolved -Recurse -Force
        }
    }
}
