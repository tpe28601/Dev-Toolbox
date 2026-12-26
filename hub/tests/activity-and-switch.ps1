$ErrorActionPreference='Stop'
function Get-TestFunctions($file,$names) {
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $file).Path,[ref]$null,[ref]$null)
[scriptblock]::Create(($ast.FindAll({param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -in $names},$true).Extent.Text -join "`n"))
}
. ./hub/Tool-Updates.ps1
. ./hub/Tool-Install.ps1
. ./hub/Tool-Library.ps1
. (Get-TestFunctions ./hub/Hub-Web.ps1 ('Get-Activity ConvertTo-TimeMs Read-JsonlTail Cut-Text' -split ' '))
$env:DEVTOOLBOX_DATA = Join-Path $env:HOME ('test_activity_'+[guid]::NewGuid())
$null=New-Item -ItemType Directory -Force -Path "$env:DEVTOOLBOX_DATA/build-runner","$env:DEVTOOLBOX_DATA/git-ref-manager","$env:DEVTOOLBOX_DATA/agents-cfg-manager"
$ts=(Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
1..44 |%{ @{endedAt=$ts;state='success';recipe="sample$_"} | ConvertTo-Json -Compress } | Set-Content "$env:DEVTOOLBOX_DATA/build-runner/history.jsonl"
@(@{kind='sync-preview';state='Failed';endedAt=$ts},@{kind='fetch';state='Cancelled';endedAt=$ts})|%{ConvertTo-Json $_ -Compress}|Set-Content "$env:DEVTOOLBOX_DATA/git-ref-manager/history.jsonl"
1..5|%{ @{time=$ts;action='copy';status='fail'} | ConvertTo-Json -Compress } | Set-Content "$env:DEVTOOLBOX_DATA/agents-cfg-manager/history.jsonl"
$r=Get-Activity 40
$r.today|ConvertTo-Json -Compress
$r.tools[1].last|ConvertTo-Json -Compress
$ToolUpdateStore = Join-Path $env:HOME ('test_swap_'+[guid]::NewGuid())
$toolId='code-flow'; $d=Join-Path $ToolUpdateStore $toolId
$null=New-Item -Type Directory -Force -Path $d
[IO.File]::WriteAllText("$d/active.txt","2.0.0")
[IO.File]::WriteAllText("$d/pinned.txt","2.0.0")
$script:calls=@();$script:first=@{managed=$true;url='test';pid=1};$script:later=$null
function Invoke-HubMain($name){
$script:calls+=$name
switch($name){'status'{if($script:later -and @($script:calls -eq 'status').Count -gt 1){return $script:later};return $script:first} 'version'{return '1.0.0'} 'start'{return @{url='test';pid=2}} 'busy'{return 'busy!'}}
}
function Stop-RunningTool { $script:calls+='STOP';return $true }
function Invoke-ToolHttp { return @{ok=$false} }
$Link=@{skipBusy=$false}
$tool=@{Id=$toolId;Source='bundled';Version='2.0.0'}
$offer=@{stored=$true;pick=$true;bundled=$true;version='1.0.0'}
try { Invoke-ToolUpdate $tool $offer $true } catch { "$_" }
"single: $calls active=$(Read-ActiveToolVersion $d) pinned=$(Read-HeldToolVersion $d)"
$script:calls=@();$Link.skipBusy=$true
try { Invoke-ToolUpdate $tool $offer $true } catch { "$_" }
"queue: $calls active=$(Read-ActiveToolVersion $d) pinned=$(Read-HeldToolVersion $d)"
# 安裝期間才在 Hub 外啟動，或換了行程：不停止、不換版本
$Link.skipBusy=$false;$script:first=$null;$script:later=@{managed=$false;url='test';pid=3}
$script:calls=@()
try { Invoke-ToolUpdate $tool $offer $false } catch { }
"outside: $calls active=$(Read-ActiveToolVersion $d) pinned=$(Read-HeldToolVersion $d)"
$script:first=@{managed=$true;url='test';pid=1};$script:later=@{managed=$true;url='test';pid=3}
$script:calls=@()
try { Invoke-ToolUpdate $tool $offer $true } catch { }
"restarted: $calls active=$(Read-ActiveToolVersion $d) pinned=$(Read-HeldToolVersion $d)"
