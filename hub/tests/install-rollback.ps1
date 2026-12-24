$ErrorActionPreference='Stop'
. ./hub/Tool-Updates.ps1
$root=Join-Path $env:HOME ('rb'+[guid]::NewGuid().ToString('N')); $store=Join-Path $root 'updates'
Add-Type -AssemblyName System.IO.Compression.FileSystem
function New-Case { $d=Join-Path $store 'git-ref-manager'; if(Test-Path $d){Remove-Item $d -Recurse -Force}
  $v=Join-Path $d '0.0.2'; [void][IO.Directory]::CreateDirectory($v); $m='{"specVersion":1,"kind":"tool","id":"git-ref-manager","name":"g","version":"0.0.2","runtime":{"kind":"powershell"},"web":{"entry":"web.ps1","defaultPort":8954,"health":"/api/health"}}'
  [IO.File]::WriteAllText("$v/tool.json",$m); [IO.File]::WriteAllText("$v/web.ps1",'x'); [IO.File]::WriteAllText("$v/old.txt",'old'); [IO.File]::WriteAllText("$d/active.txt",'0.0.2')
  $p=Join-Path $root 'p'; [void][IO.Directory]::CreateDirectory($p); [IO.File]::WriteAllText("$p/tool.json",$m); [IO.File]::WriteAllText("$p/web.ps1",'x'); $z=Join-Path $root 'g.zip'; if(Test-Path $z){Remove-Item $z}; [IO.Compression.ZipFile]::CreateFromDirectory($p,$z)
  $script:v=$v; $script:d=$d; [pscustomobject]@{version='0.0.2';size=(Get-Item $z).Length;sha256=(Get-FileHash $z -Algorithm SHA256).Hash;preparedZip=$z} }
$tool=[pscustomobject]@{Id='git-ref-manager';Version='0.0.2';Dir=''}
$offer=New-Case; $script:seen=$null; $msg=''
try { [void](Install-ToolRelease $store $tool $offer {} { if(Test-Path "$v/old.txt"){throw '沒換到新的'}; throw '健康檢查失敗' } { $script:seen=Test-Path "$v/old.txt" } -AnyVersion) } catch { $msg="$_" }
"還原 $((Test-Path "$v/old.txt") -and $msg -eq '健康檢查失敗' -and -not @(Get-ChildItem $d -Directory -Force | ? Name -like '.stage*').Count) 重啟時已還原 $script:seen $msg"
$offer=New-Case; $script:called=$false; $script:fs=$null; $msg=''
try { [void](Install-ToolRelease $store $tool $offer {} { $script:fs=[IO.File]::Open("$v/web.ps1",'Open','Read','Read'); throw '健康檢查失敗' } { $script:called=$true } -AnyVersion) } catch { $msg="$_" }
if($script:fs){$script:fs.Dispose()}
"占用 $($msg -match '搬不回去，已保留在') $(@(Get-ChildItem $d -Recurse -Force -Filter old.txt).Count -eq 1) $(-not $script:called) $msg"

# 版本指標寫不進去。目前版本 0.0.1，重裝本機已有的 0.0.2
function Set-Old { [void][IO.Directory]::CreateDirectory("$d/0.0.1"); [IO.File]::WriteAllText("$d/0.0.1/tool.json",'{"id":"git-ref-manager","version":"0.0.1"}'); [IO.File]::WriteAllText("$d/active.txt",'0.0.1') }
function Hold-Pointer { [IO.File]::Open("$d/active.txt",'Open','Read','Read') }
$offer=New-Case; Set-Old; $script:arg='無'; $msg=''
try { [void](Install-ToolRelease $store $tool $offer {} { [void][IO.Directory]::CreateDirectory("$stage/active.txt"); throw '健康檢查失敗' } { $script:arg="[$($args[0])]" } -AnyVersion) } catch { $msg="$_" }
"指標暫存壞掉 $((Get-Content "$d/active.txt") -eq '0.0.1' -and (Test-Path "$v/old.txt") -and $script:arg -eq '[]' -and $msg -eq '健康檢查失敗') $msg"
$offer=New-Case; Set-Old; $script:arg='無'; $msg=''
try { [void](Install-ToolRelease $store $tool $offer {} { $script:fs=Hold-Pointer; $script:ps=[PowerShell]::Create().AddScript({param($f) Start-Sleep -Milliseconds 1000; $f.Dispose()}).AddArgument($script:fs); [void]$script:ps.BeginInvoke(); throw '健康檢查失敗' } { $script:arg="[$($args[0])]" } -AnyVersion) } catch { $msg="$_" }
"指標短暫占用 $((Get-Content "$d/active.txt") -eq '0.0.1' -and (Test-Path "$v/old.txt") -and $script:arg -eq '[]' -and $msg -eq '健康檢查失敗') $msg"
$offer=New-Case; Set-Old; $script:arg='無'; $msg=''
try { [void](Install-ToolRelease $store $tool $offer {} { $script:fs=Hold-Pointer; throw '健康檢查失敗' } { $script:arg="[$($args[0])]" } -AnyVersion) } catch { $msg="$_" }
$script:fs.Dispose()
"指標一直占用 $((Test-Path "$v/old.txt") -and $script:arg -match '改不回去' -and $msg -match '健康檢查失敗.*版本指標改不回去') $msg"
. ./hub/Tool-Library.ps1; . ./hub/Tool-Install.ps1
$offer=New-Case; Set-Old; $script:arg='無'; $msg=''
try { [void](Switch-StoredTool $store $tool ([pscustomobject]@{version='0.0.2'}) {} { [void][IO.Directory]::CreateDirectory("$stage/active.txt"); throw '健康檢查失敗' } { $script:arg="[$($args[0])]" }) } catch { $msg="$_" }
"切換版本 $((Get-Content "$d/active.txt") -eq '0.0.1' -and $script:arg -eq '[]' -and $msg -eq '健康檢查失敗') $msg"
