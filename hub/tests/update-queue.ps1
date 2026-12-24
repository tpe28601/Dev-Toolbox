$ErrorActionPreference='Stop'
function Get-TestFunctions($file,$names) {
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $file).Path,[ref]$null,[ref]$null)
[scriptblock]::Create(($ast.FindAll({param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -in $names},$true).Extent.Text -join "`n"))
}
. ./hub/Tool-Jobs.ps1
. (Get-TestFunctions ./hub/Hub-Web.ps1 ('Get-JobsInfo Get-ActiveJobs Test-JobsFresh Get-ToolBusyReason Step-UpdateQueue Test-UpdateQueueRunning Test-UpdateRunning Step-UpdateJob Start-UpdateQueue' -split ' '))
$id='code-flow'
$script:ToolStarting=@{}
$old=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()-60000
$script:JobWatch=@{Data=@{done=9;state=@{$id=@{ok=$true;at=$old}};jobs=@{$id=@()}}}
$ask=@{Number=10;Deadline=(Get-Date).AddSeconds(-1)}
$script:UpdateJob=@{State='running';Tool=@{Id=$id};Link=@{ask='busy'};Ask=$ask}
Step-UpdateJob
"timeout: fresh=$(Test-JobsFresh $ask) status=$((Get-JobsInfo $id).status) block=[$($UpdateJob.Link.answer.value)]"
$JobWatch.Data.state[$id].ok=$false
"failed: status=$((Get-JobsInfo $id).status) block=[$(Get-ToolBusyReason $id)]"
$JobWatch.Data.state[$id]=@{ok=$true;at=$old;round=10}
$JobWatch.Data.jobs[$id]=@(@{id='1'})
"busy: block=[$(Get-ToolBusyReason $id)]"
function Get-UpdatableTool($item){@{Id=$item;Name=$item;Installed=$true;Version="1"}}
function Request-JobsFresh { @{Number=9;Deadline=(Get-Date).AddSeconds(5)} }
function Get-ToolStatus($item){@{managed=$true}}
function Start-UpdateJob($t,$o,$kind,$restart,[switch]$SkipBusy) { $script:UpdateJob=@{State=$(if($t.Id -eq 'a'){'failed'}else{'done'});Error='test';Link=@{}} }
$offer=@{current='1';offer=@{version='2'};expires=(Get-Date).AddDays(1)}
$script:ToolUpdateOffers=@{a=$offer;'code-flow'=$offer;c=$offer}
Start-UpdateQueue @(@{id='a';version='2'},@{id=$id;version='2'},@{id='c';version='2'})
1..12|ForEach-Object { Step-UpdateQueue }
"queue=$($UpdateQueue.Rows.state -join ',')"
$script:res=@{job=@{state='idle'}}
function Get-JobJson($url){$script:res}
$seen=@{ready=$false;last=0}
$prev=Get-ToolJobs $id url @() $seen
$script:res.job=@{id=1;platform="X";state='running';startedAt=1.0}
$prev=Get-ToolJobs $id url $prev.active $seen
$script:res.job=@{id=2;platform="Y";state='running';startedAt=4.0}
$next=Get-ToolJobs $id url $prev.active $seen
"code flow: before=$($prev.active.id) after=$($next.active.id) ended=$($next.ended.Count)"

$script:res.job=@{id=2;platform='Y';state='failed';error=@{message='sample'}}
$last=Get-ToolJobs $id url $next.active $seen
$again=Get-ToolJobs $id url $last.active $seen
"second failed: ended=$($last.ended.id) repeat=$($again.ended.Count)"
$script:res=@{result=@(@{id='one';state='failed';message='demo'})}
$seen=@{ready=$false;done=@{}}
$first=Get-ToolJobs build-runner url @() $seen
$script:res.result+=@{id='two';state='failed';message='demo'}
$second=Get-ToolJobs build-runner url $first.active $seen
$third=Get-ToolJobs build-runner url $second.active $seen
"build: initial=$($first.ended.Count) next=$($second.ended.id) repeat=$($third.ended.Count)"
