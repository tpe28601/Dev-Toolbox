$ErrorActionPreference='Stop'
. ./hub/Tool-Jobs.ps1
$script:cycle=1
function Get-JobJson($url){
 if($url -match '/api/state$'){return @{activeJob=$null}}
 if($url -match 'id=7&'){return @{id=7;kind='fetch';state='Failed';error='sample failure'}}
 if($script:cycle -eq 1){throw 'sample timeout'}
 return @{id=8;kind='fetch';state='Running'}
}
$seen=@{ready=$true;last=6}
$before=@([pscustomobject]@{id='7';title='job 7';startedAt=1L})
try { $first=Get-ToolJobs git-ref-manager url $before $seen; "first=$($first.ended.id) cursor=$($seen.last)" } catch { "error=$_ cursor=$($seen.last)" }
$script:cycle=2
$second=Get-ToolJobs git-ref-manager url $before $seen
"retry notifications=$($second.ended.Count) cursor=$($seen.last)"
