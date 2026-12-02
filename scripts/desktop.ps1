param(
    [Parameter(Mandatory=$true)][ValidateSet('snapshot','select','capture','point','activate','expand','click','read','type','clear-own-draft','key')][string]$Action,
    [Parameter(Mandatory=$true)][string]$Snapshot,
    [string]$Ref,
    [string]$InputFile,
    [ValidateSet('Enter','Escape','Home','Down','Up','End','Tab')][string]$Key,
    [long]$WindowHandle = 0,
    [int]$X = -1,
    [int]$Y = -1,
    [switch]$AllowPlaceholder,
    [string]$Title
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class ResearchDesktop {
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,UIntPtr e);
    [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] a,int size);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public UNION u; }
    [StructLayout(LayoutKind.Explicit)] public struct UNION {
        [FieldOffset(0)] public KEYBDINPUT k;
        [FieldOffset(0)] public MOUSEINPUT m;
    }
    [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT {
        public ushort vk,scan; public uint flags,time; public UIntPtr extra;
    }
    [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT {
        public int x,y; public uint data,flags,time; public UIntPtr extra;
    }
    public static void TypeUnicode(string text) {
        foreach(char c in text) {
            var a = new INPUT[2];
            a[0].type=1; a[0].u.k.scan=c; a[0].u.k.flags=4;
            a[1].type=1; a[1].u.k.scan=c; a[1].u.k.flags=6;
            if(SendInput(2,a,Marshal.SizeOf(typeof(INPUT)))!=2) throw new Exception("SendInput failed");
        }
    }
}
'@
$null = [ResearchDesktop]::SetProcessDPIAware()

function Get-AppWindow {
    $windows = @(Get-Process ChatGPT -ErrorAction SilentlyContinue | Where-Object MainWindowHandle -ne 0)
    if ($WindowHandle -ne 0) {
        $windows = @($windows | Where-Object { $_.MainWindowHandle -eq $WindowHandle })
    }
    if ($windows.Count -ne 1) { throw '需要一个可识别的 ChatGPT 主窗口；多窗口时传入 -WindowHandle' }
    return [System.Windows.Automation.AutomationElement]::FromHandle($windows[0].MainWindowHandle)
}

function Get-Elements($window) {
    return $window.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
}

function Get-Value($element) {
    $pattern = $null
    if ($element.Current.ControlType -eq [System.Windows.Automation.ControlType]::Document -and $element.TryGetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern,[ref]$pattern)) {
        return $pattern.DocumentRange.GetText(-1)
    }
    if ($element.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern,[ref]$pattern)) {
        return $pattern.Current.Value
    }
    if ($element.TryGetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern,[ref]$pattern)) {
        return $pattern.DocumentRange.GetText(-1)
    }
    return $element.Current.Name
}

function Assert-Foreground($window) {
    $handle = [IntPtr]$window.Current.NativeWindowHandle
    $null = [ResearchDesktop]::SetForegroundWindow($handle)
    Start-Sleep -Milliseconds 150
    if ([ResearchDesktop]::GetForegroundWindow() -ne $handle) {
        throw '无法激活 ChatGPT 窗口；没有发送任何键盘输入'
    }
}

function Click-Element($window,$element) {
    if ($element.Current.IsOffscreen -or -not $element.Current.IsEnabled) {
        throw '目标控件不可见或不可用，请重新 snapshot'
    }
    Assert-Foreground $window
    $pattern = $null
    if ($element.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern,[ref]$pattern)) {
        $pattern.Invoke()
        return
    }
    $rect = $element.Current.BoundingRectangle
    if ($rect.Width -le 0 -or $rect.Height -le 0) { throw '控件没有有效位置' }
    $null = [ResearchDesktop]::SetCursorPos([int]($rect.X+$rect.Width/2),[int]($rect.Y+$rect.Height/2))
    [ResearchDesktop]::mouse_event(2,0,0,0,[UIntPtr]::Zero)
    [ResearchDesktop]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
}

$window = Get-AppWindow
if ($Action -eq 'select') {
    if ([string]::IsNullOrWhiteSpace($Title)) { throw 'select 需要从当前界面核实的 -Title' }
    $candidates = @((Get-Elements $window) | Where-Object {$_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button -and $_.Current.Name -eq $Title})
    if ($candidates.Count -ne 1) { throw '对话名称没有唯一匹配；请使用界面搜索核实，不猜测' }
    Click-Element $window $candidates[0]
    $selected=$false
    for ($attempt=0;$attempt -lt 20;$attempt++) {
        Start-Sleep -Milliseconds 500
        $documents=@((Get-Elements $window) | Where-Object {$_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Document -and $_.Current.Name -eq $Title})
        if ($documents.Count -gt 0) { $selected=$true; break }
    }
    if (-not $selected) { throw '未进入指定对话；不执行写操作' }
    $Action='snapshot'
}
if ($Action -eq 'activate') {
    Assert-Foreground $window
    '{"activated":true}'
    exit 0
}
if ($Action -eq 'snapshot') {
    $rows = @()
    $index = 0
    foreach ($element in (Get-Elements $window)) {
        $current = $element.Current
        if ([string]::IsNullOrWhiteSpace($current.Name) -and $current.ControlType -ne [System.Windows.Automation.ControlType]::Edit) { continue }
        $rows += [ordered]@{
            ref = "e$index"
            runtime_id = ($element.GetRuntimeId() -join ',')
            name = $current.Name
            type = $current.ControlType.ProgrammaticName
            offscreen = $current.IsOffscreen
            enabled = $current.IsEnabled
            patterns = @($element.GetSupportedPatterns() | ForEach-Object ProgrammaticName)
        }
        $index++
    }
    $rect = $window.Current.BoundingRectangle
    $documentNames = @($rows | Where-Object type -eq 'ControlType.Document' | ForEach-Object name)
    $data = [ordered]@{window_handle=$window.Current.NativeWindowHandle; captured_at=[DateTimeOffset]::UtcNow.ToString('o'); documents=$documentNames; rectangle=@{x=$rect.X;y=$rect.Y;width=$rect.Width;height=$rect.Height}; elements=$rows}
    $directory = Split-Path -Parent ([IO.Path]::GetFullPath($Snapshot))
    $null = [IO.Directory]::CreateDirectory($directory)
    [IO.File]::WriteAllText([IO.Path]::GetFullPath($Snapshot),($data | ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))
    [ordered]@{snapshot=[IO.Path]::GetFullPath($Snapshot);elements=$rows.Count;window_handle=$window.Current.NativeWindowHandle} | ConvertTo-Json -Compress
    exit 0
}
if ($Action -eq 'capture') {
    Assert-Foreground $window
    Add-Type -AssemblyName System.Drawing
    $rect = $window.Current.BoundingRectangle
    $bitmap = [Drawing.Bitmap]::new([int]$rect.Width,[int]$rect.Height)
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.CopyFromScreen([int]$rect.X,[int]$rect.Y,0,0,$bitmap.Size)
        $bitmap.Save([IO.Path]::GetFullPath($Snapshot),[Drawing.Imaging.ImageFormat]::Png)
    } finally { $graphics.Dispose(); $bitmap.Dispose() }
    [ordered]@{image=[IO.Path]::GetFullPath($Snapshot)} | ConvertTo-Json -Compress
    exit 0
}

$saved = Get-Content -Raw -LiteralPath $Snapshot -Encoding UTF8 | ConvertFrom-Json
if ($saved.window_handle -ne $window.Current.NativeWindowHandle) { throw '窗口已改变，请重新 snapshot' }
if (([DateTimeOffset]::UtcNow-[DateTimeOffset]::Parse($saved.captured_at)).TotalSeconds -gt 120) { throw '快照超过 120 秒，请重新 snapshot' }
$currentDocuments = @((Get-Elements $window) | Where-Object {$_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Document} | ForEach-Object {$_.Current.Name})
if (($currentDocuments -join "`n") -ne ($saved.documents -join "`n")) { throw '当前对话已变化，拒绝操作，请重新 snapshot' }
if ($Action -eq 'point') {
    $rect = $window.Current.BoundingRectangle
    if ($X -lt 0 -or $Y -lt 0 -or $X -ge $rect.Width -or $Y -ge $rect.Height) { throw '坐标超出 App 窗口' }
    if ($rect.X -ne $saved.rectangle.x -or $rect.Y -ne $saved.rectangle.y -or $rect.Width -ne $saved.rectangle.width -or $rect.Height -ne $saved.rectangle.height) { throw '窗口位置或大小已变化，重新捕获截图' }
    Assert-Foreground $window
    $null = [ResearchDesktop]::SetCursorPos([int]($rect.X+$X),[int]($rect.Y+$Y))
    [ResearchDesktop]::mouse_event(2,0,0,0,[UIntPtr]::Zero)
    [ResearchDesktop]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
    '{"clicked":true}'
    exit 0
}
if ([string]::IsNullOrWhiteSpace($Ref)) { throw '必须提供当前快照中的 -Ref' }
$target = @($saved.elements | Where-Object ref -eq $Ref)
if ($target.Count -ne 1) { throw '快照引用无效' }
$matches = @((Get-Elements $window) | Where-Object { ($_.GetRuntimeId() -join ',') -eq $target[0].runtime_id })
if ($matches.Count -ne 1) { throw '控件已失效，请重新 snapshot' }
$element = $matches[0]
if ($element.Current.Name -ne $target[0].name -or $element.Current.ControlType.ProgrammaticName -ne $target[0].type) { throw '控件内容已变化，请重新 snapshot' }

switch ($Action) {
    'clear-own-draft' {
        if ($element.Current.ControlType -ne [System.Windows.Automation.ControlType]::Edit) { throw '仅可清理 Edit 草稿' }
        $expected = [IO.File]::ReadAllText([IO.Path]::GetFullPath($InputFile),[Text.Encoding]::UTF8)
        if ([string]::IsNullOrEmpty($expected) -or (Get-Value $element) -ne $expected) { throw '草稿与本次写入内容不匹配，拒绝清理' }
        Assert-Foreground $window
        $element.SetFocus()
        $pattern=$null
        if ($element.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern,[ref]$pattern) -and -not $pattern.Current.IsReadOnly) {
            $pattern.SetValue('')
        } else {
            throw '无法安全清理草稿；保留原文，不发送'
        }
        for ($attempt=0;$attempt -lt 20;$attempt++) {
            $remaining = (Get-Value $element).Trim()
            if ([string]::IsNullOrWhiteSpace($remaining) -or $remaining -eq $element.Current.Name.Trim()) { break }
            Start-Sleep -Milliseconds 100
        }
        $remaining = (Get-Value $element).Trim()
        if (-not [string]::IsNullOrWhiteSpace($remaining) -and $remaining -ne $element.Current.Name.Trim()) { throw '草稿清理失败' }
        '{"cleared_own_draft":true}'
    }
    'expand' {
        Assert-Foreground $window
        $element.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand()
        '{"expanded":true}'
    }
    'read' { [ordered]@{ref=$Ref;text=(Get-Value $element)} | ConvertTo-Json -Depth 3 }
    'click' { Click-Element $window $element; '{"clicked":true}' }
    'type' {
        if ($element.Current.ControlType -ne [System.Windows.Automation.ControlType]::Edit) { throw 'type 仅接受 Edit 控件' }
        $pattern = $null
        if (-not $element.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern,[ref]$pattern) -and -not $element.TryGetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern,[ref]$pattern)) { throw '无法验证输入框草稿，拒绝写入' }
        $draft = (Get-Value $element).Trim()
        $isPlaceholder = $AllowPlaceholder -and $draft -eq $element.Current.Name.Trim()
        if (-not [string]::IsNullOrWhiteSpace($draft) -and -not $isPlaceholder) { throw '输入框有草稿，拒绝覆盖' }
        $content = [IO.File]::ReadAllText([IO.Path]::GetFullPath($InputFile),[Text.Encoding]::UTF8)
        if ($content.Length -eq 0 -or $content.Length -gt 60000) { throw '输入须为 1–60000 字符' }
        Assert-Foreground $window
        $element.SetFocus()
        $expectedFocus = $element.GetRuntimeId() -join ','
        for ($attempt=0;$attempt -lt 20;$attempt++) {
            if (([System.Windows.Automation.AutomationElement]::FocusedElement.GetRuntimeId() -join ',') -eq $expectedFocus) { break }
            Start-Sleep -Milliseconds 100
        }
        if (([System.Windows.Automation.AutomationElement]::FocusedElement.GetRuntimeId() -join ',') -ne $expectedFocus) { throw '输入框未获得焦点' }
        $valuePattern = $null
        if ($element.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern,[ref]$valuePattern) -and -not $valuePattern.Current.IsReadOnly) {
            $valuePattern.SetValue($content)
        } else {
            # Unicode 输入不使用或覆盖剪贴板；换行由界面控件处理。
            if ($content.Contains("`n") -or $content.Contains("`r")) { throw '该输入框不支持直接设置多行文本；请将请求转成单行 JSON 后重试' }
            [ResearchDesktop]::TypeUnicode($content)
        }
        for ($attempt=0;$attempt -lt 20;$attempt++) {
            if ((Get-Value $element).Trim() -eq $content.Trim()) { break }
            Start-Sleep -Milliseconds 100
        }
        if ((Get-Value $element).Trim() -ne $content.Trim()) { throw '输入回读不一致；未提交，请检查草稿' }
        '{"typed":true,"submitted":false}'
    }
    'key' {
        if ([string]::IsNullOrWhiteSpace($Key)) { throw '缺少 -Key' }
        Assert-Foreground $window
        $element.SetFocus()
        $appShell = New-Object -ComObject WScript.Shell
        $appShell.SendKeys('{' + $Key.ToUpperInvariant() + '}')
        '{"key_sent":true}'
    }
}
