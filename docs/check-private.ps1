# 用本機的關鍵字清單掃描 docs\ 與 9 份 README，commit 前執行。
# 清單不進 repo：一行一個關鍵字，不分大小寫；空行和 # 開頭的行略過。
# exit code：0 沒有命中、1 有命中、5 清單不存在或是空的
param(
    [string]$WordList = (Join-Path $env:LOCALAPPDATA 'DevToolbox\docs-private-words.txt')
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

if (-not (Test-Path -LiteralPath $WordList)) {
    Write-Host "找不到關鍵字清單：$WordList"
    Write-Host '請建立這個檔案（UTF-8），一行一個不能公開的關鍵字，再重新執行。'
    exit 5
}
$words = @(Get-Content -LiteralPath $WordList -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
if ($words.Count -eq 0) {
    Write-Host "關鍵字清單是空的：$WordList"
    exit 5
}

$skip = '\\(node_modules|superpowers|\.vitepress\\(cache|dist))\\'
$files = @(Get-ChildItem -LiteralPath $PSScriptRoot -Recurse -File |
    Where-Object { $_.FullName -notmatch $skip -and $_.Extension -in '.md', '.mjs', '.js', '.ts', '.json', '.yml', '.css', '.svg', '.ps1', '.py', '.vue', '.txt' } |
    ForEach-Object { $_.FullName })
$files += Join-Path $root 'README.md'
$modules = Select-String -LiteralPath (Join-Path $root '.gitmodules') -Pattern '^\s*path = (.+)$'
$files += @($modules | ForEach-Object { Join-Path $root (Join-Path $_.Matches[0].Groups[1].Value.Trim() 'README.md') })

$hits = @(Select-String -LiteralPath $files -Pattern $words -SimpleMatch -Encoding UTF8)
foreach ($hit in $hits) {
    Write-Host ('{0}:{1}  [{2}]' -f $hit.Path.Substring($root.Length + 1), $hit.LineNumber, $hit.Pattern)
}
Write-Host ("掃描 {0} 個檔案，命中 {1} 行。" -f $files.Count, $hits.Count)
if ($hits.Count) { exit 1 }
exit 0
