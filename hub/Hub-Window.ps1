# 開啟 Hub 畫面（Hub-Web.ps1 與 Hub-Tray.ps1 共用）。
# 預設用 Edge 的應用程式模式（沒有分頁與網址列的獨立視窗）；
# 設定關閉、找不到 Edge 或啟動失敗時，用預設瀏覽器開分頁。
function Find-EdgeExe {
    foreach ($key in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe') {
        try {
            $p = ([string](Get-Item -LiteralPath $key -ErrorAction Stop).GetValue('')).Trim('"')
            if ($p -and [IO.File]::Exists($p)) { return $p }
        } catch { }
    }
    foreach ($base in ${env:ProgramFiles(x86)}, $env:ProgramFiles, $env:LOCALAPPDATA) {
        if (-not $base) { continue }
        $p = [IO.Path]::Combine($base, 'Microsoft\Edge\Application\msedge.exe')
        if ([IO.File]::Exists($p)) { return $p }
    }
    return $null
}

# 獨立視窗的標題就是網頁標題，用 Windows 內建的 UI Automation 依標題找（一般瀏覽器視窗的標題會多出瀏覽器名稱，不會符合）
function Find-HubWindow([string]$TitlePattern) {
    try {
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes -ErrorAction Stop
        $byClass = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ClassNameProperty, 'Chrome_WidgetWin_1')
        foreach ($w in [Windows.Automation.AutomationElement]::RootElement.FindAll([Windows.Automation.TreeScope]::Children, $byClass)) {
            try { if ($w.Current.Name -cmatch $TitlePattern) { $w } } catch { }
        }
    } catch { }
}

function Show-HubWindow {
    # 把已經開著的獨立視窗帶到前面；沒有就回 $false
    $w = @(Find-HubWindow '^Dev-Toolbox$') | Select-Object -First 1
    if (-not $w) { return $false }
    try {
        $p = $w.GetCurrentPattern([Windows.Automation.WindowPattern]::Pattern)
        if ($p.Current.WindowVisualState -eq 'Minimized') { $p.SetWindowVisualState('Normal') }
        # Edge 的視窗不接受 UI Automation 的 SetFocus，改用 Win32；Windows 不准搶到前面時工作列會閃爍
        if (-not ('DevToolbox.HubNative' -as [type])) {
            Add-Type -Namespace DevToolbox -Name HubNative -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr hWnd);'
        }
        [void][DevToolbox.HubNative]::SetForegroundWindow([IntPtr]$w.Current.NativeWindowHandle)
        return $true
    } catch { return $false }
}

function Close-HubWindow([switch]$All) {
    # 平常只關網頁自己標記為「Hub 已關閉 [代碼]」的獨立視窗；從通知區關閉 Hub 時（-All）連開著的 Hub 視窗一起關
    $pattern = if ($All) { '^(Dev-Toolbox|Hub 已關閉 \[[0-9a-f-]{36}\])$' } else { '^Hub 已關閉 \[[0-9a-f-]{36}\]$' }
    foreach ($w in @(Find-HubWindow $pattern)) {
        try { $w.GetCurrentPattern([Windows.Automation.WindowPattern]::Pattern).Close() } catch { }
    }
}

function Open-HubWindow([string]$Url, [bool]$AppWindow, [string]$ToolId) {
    $query = if ($ToolId) { "tool=$ToolId" } else { '' }
    if ($AppWindow) {
        # window=app 讓網頁知道自己在獨立視窗裡
        $edge = Find-EdgeExe
        if ($edge) {
            try { Start-Process -FilePath $edge -ArgumentList "--app=$Url/?window=app$(if ($query) { "&$query" })" -ErrorAction Stop; return } catch { }
        }
    }
    Start-Process $(if ($query) { "$Url/?$query" } else { $Url })
}
