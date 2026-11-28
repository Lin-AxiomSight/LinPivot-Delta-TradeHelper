#requires -RunAsAdministrator
# ============================================================
#  麟枢・LinPivot · 三角洲交易行助手  (模块化重构版)
# ============================================================

#region ---------- 0. 依赖 / DPI 感知 ----------
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName Microsoft.VisualBasic

Add-Type @"
using System;
using System.Runtime.InteropServices;
public class DpiHelper {
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
}
"@
try { [DpiHelper]::SetProcessDpiAwarenessContext([IntPtr](-4)) | Out-Null } catch {}
#endregion

#region ---------- 1. Native / Win32 封装 ----------
Add-Type @"
using System;
using System.Runtime.InteropServices;

[StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
[StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
[StructLayout(LayoutKind.Sequential)] public struct HARDWAREINPUT { public uint uMsg; public ushort wParamL; public ushort wParamH; }
[StructLayout(LayoutKind.Explicit)]   public struct INPUTUNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; [FieldOffset(0)] public HARDWAREINPUT hi; }
[StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public INPUTUNION u; }
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

public class Native {
    [DllImport("user32.dll", SetLastError=true)] public static extern uint SendInput(uint n, INPUT[] arr, int cb);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vk);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr h, int id, uint mod, uint vk);
    [DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr h, int id);
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll", SetLastError=true)] public static extern bool DestroyIcon(IntPtr hIcon);
    [DllImport("user32.dll")] public static extern bool ClipCursor(IntPtr lpRect);

    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }

    const uint INPUT_MOUSE = 0, INPUT_KEYBOARD = 1;
    const uint KEYEVENTF_KEYUP = 0x0002;
    const uint MOUSEEVENTF_LEFTDOWN = 0x0002, MOUSEEVENTF_LEFTUP = 0x0004;

    public static void KeyDown(ushort vk) {
        var a = new INPUT[1]; a[0].type = INPUT_KEYBOARD; a[0].u.ki.wVk = vk;
        SendInput(1, a, Marshal.SizeOf(typeof(INPUT)));
    }
    public static void KeyUp(ushort vk) {
        var a = new INPUT[1]; a[0].type = INPUT_KEYBOARD; a[0].u.ki.wVk = vk; a[0].u.ki.dwFlags = KEYEVENTF_KEYUP;
        SendInput(1, a, Marshal.SizeOf(typeof(INPUT)));
    }
    public static void MouseDown() {
        var a = new INPUT[1]; a[0].type = INPUT_MOUSE; a[0].u.mi.dwFlags = MOUSEEVENTF_LEFTDOWN;
        SendInput(1, a, Marshal.SizeOf(typeof(INPUT)));
    }
    public static void MouseUp() {
        var a = new INPUT[1]; a[0].type = INPUT_MOUSE; a[0].u.mi.dwFlags = MOUSEEVENTF_LEFTUP;
        SendInput(1, a, Marshal.SizeOf(typeof(INPUT)));
    }

    public static bool ClipCursorToRect(int left, int top, int right, int bottom) {
        var rect = new RECT { Left = left, Top = top, Right = right, Bottom = bottom };
        IntPtr ptr = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(RECT)));
        try {
            Marshal.StructureToPtr(rect, ptr, false);
            return ClipCursor(ptr);
        } finally {
            Marshal.FreeHGlobal(ptr);
        }
    }
    public static void ClipCursorRelease() { ClipCursor(IntPtr.Zero); }
}
"@
#endregion

#region ---------- 2. 单实例 / 控制台隐藏 ----------
$script:MutexName = "Global\LinShuWarehouseHelper_v1"
$script:AppMutex = $null
try {
    $createdNew = $false
    $script:AppMutex = [System.Threading.Mutex]::new($true, $script:MutexName, [ref]$createdNew)
    if (-not $createdNew) {
        [System.Windows.Forms.MessageBox]::Show(
            "麟枢 已在运行，请勿重复启动。`n`n如需重新配置，请直接操作已有的窗口或托盘图标。",
            "麟枢", "OK", "Information") | Out-Null
        exit
    }
} catch { Write-Warning "单实例检测失败：$_" }

$consolePtr = [Native]::GetConsoleWindow()
if ($consolePtr -ne [IntPtr]::Zero) { [Native]::ShowWindow($consolePtr, 0) | Out-Null }
#endregion

#region ---------- 3. 常量与默认配置 ----------
$script:ScriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:ConfigPath = Join-Path $script:ScriptDir "config.json"

$script:StepDefs = @(
    @{ Id = "s1"; Type = "key";   VkList = @(0x12, 0x44); VkLabel = "Alt+D";       Label = "右键后点击出售" }
    @{ Id = "s2"; Type = "click"; Label = "上架按钮";                           Prompt = "鼠标移到【上架按钮】中心" }
    @{ Id = "s3"; Type = "click"; Label = "点击价格输入框";                     Prompt = "鼠标移到【右侧<价格输入框>】中心" }
    @{ Id = "s4"; Type = "key";   VkList = @(0x08, 0x0D); VkLabel = "退格+回车";  Label = "清空价格输入框" }
    @{ Id = "s5"; Type = "click"; Label = "价格柱子选择";                       Prompt = "鼠标移到【右——>左第二个<售价柱子>】" }
    @{ Id = "s6"; Type = "click"; Label = "选择最大出售数量";                   Prompt = "鼠标移到【右侧出售数量的<滑块>】最右端" }
    @{ Id = "s7"; Type = "click"; Label = "最终上架";                           Prompt = "鼠标移到【底部<上架按钮>】中心" }
)

$script:Config = [PSCustomObject]@{
    Hotkeys  = [PSCustomObject]@{
        Sell = @{ Vk = 0x2E; Name = "Delete" }
        Stop = @{ Vk = 0x1B; Name = "Escape" }
        Show = @{ Vk = 0x77; Name = "F8" }
    }
    Delays   = [PSCustomObject]@{
        s1 = @{ Min = 660; Max = 670 }
        s2 = @{ Min = 700; Max = 750 }
        s3 = @{ Min = 50;  Max = 100 }
        s4 = @{ Min = 50;  Max = 100 }
        s5 = @{ Min = 50;  Max = 100 }
        s6 = @{ Min = 50;  Max = 100 }
    }
    Settings = [PSCustomObject]@{
        ShowHintOnHide = $true
        StatusPos      = "TopRight"
    }
    Points   = @{}
    Screen   = @{ W = 0; H = 0 }
}
#endregion

#region ---------- 4. 通用工具 ----------
$script:rng = [System.Random]::new()
function Get-RandomDelay([int]$min, [int]$max) {
    if ($max -le $min) { return $min }
    return $script:rng.Next($min, $max + 1)
}
function New-Brush([string]$hex) {
    return [System.Windows.Media.BrushConverter]::new().ConvertFromString($hex)
}
function Get-KeyNameFromVk([int]$vk) {
    if ($vk -ge 0x30 -and $vk -le 0x39) { return [string][char]$vk }
    if ($vk -ge 0x41 -and $vk -le 0x5A) { return [string][char]$vk }
    if ($vk -ge 0x70 -and $vk -le 0x7B) { return "F$($vk - 0x6F)" }
    switch ($vk) {
        0x08 { "Backspace" } 0x09 { "Tab" } 0x0D { "Enter" } 0x1B { "Escape" }
        0x20 { "Space" } 0x2E { "Delete" } 0x25 { "Left" } 0x26 { "Up" }
        0x27 { "Right" } 0x28 { "Down" } 0x24 { "Home" } 0x23 { "End" }
        0x21 { "PageUp" } 0x22 { "PageDown" } 0x2D { "Insert" }
        default { "VK_$($vk.ToString('X2'))" }
    }
}
function Test-KeyDown([int]$vk) { return ([Native]::GetAsyncKeyState($vk) -band 0x8000) -ne 0 }
function Wait-KeyRelease([int]$vk, [int]$timeoutMs = 2000) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $timeoutMs) {
        if (-not (Test-KeyDown $vk)) { return }
        Start-Sleep -Milliseconds 10
    }
}
function Wait-ForKeyPress([int]$timeoutMs = 5000) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Start-Sleep -Milliseconds 150
    while ($sw.ElapsedMilliseconds -lt $timeoutMs) {
        for ($vk = 1; $vk -lt 255; $vk++) {
            if ($vk -eq 0x01 -or $vk -eq 0x02 -or $vk -eq 0x04) { continue }
            if (([Native]::GetAsyncKeyState($vk) -band 0x8000) -ne 0) { return $vk }
        }
        Start-Sleep -Milliseconds 15
    }
    return 0
}
#endregion

#region ---------- 5. 配置读写 ----------
function Load-Config {
    if (-not (Test-Path $script:ConfigPath)) { return }
    try {
        $raw = Get-Content -Raw -Path $script:ConfigPath -Encoding UTF8 | ConvertFrom-Json
        if ($raw.Hotkeys) {
            foreach ($k in "Sell", "Stop", "Show") {
                if ($raw.Hotkeys.$k) {
                    $script:Config.Hotkeys.$k = @{ Vk = [int]$raw.Hotkeys.$k.Vk; Name = [string]$raw.Hotkeys.$k.Name }
                }
            }
        }
        if ($raw.Delays) {
            foreach ($k in "s1", "s2", "s3", "s4", "s5", "s6") {
                if ($raw.Delays.$k) {
                    $script:Config.Delays.$k = @{ Min = [int]$raw.Delays.$k.Min; Max = [int]$raw.Delays.$k.Max }
                }
            }
        }
        if ($raw.Settings) {
            if ($null -ne $raw.Settings.ShowHintOnHide) { $script:Config.Settings.ShowHintOnHide = [bool]$raw.Settings.ShowHintOnHide }
            if ($raw.Settings.StatusPos) { $script:Config.Settings.StatusPos = [string]$raw.Settings.StatusPos }
        }
        if ($raw.Points) {
            foreach ($p in $raw.Points.PSObject.Properties) {
                $rx = if ($null -ne $p.Value.RangeX) { [int]$p.Value.RangeX } else { 0 }
                $ry = if ($null -ne $p.Value.RangeY) { [int]$p.Value.RangeY } else { 0 }
                $script:Config.Points[$p.Name] = @{
                    X = [int]$p.Value.X; Y = [int]$p.Value.Y
                    RangeX = $rx; RangeY = $ry
                    ScreenW = if ($null -ne $p.Value.ScreenW) { [int]$p.Value.ScreenW } else { 0 }
                    ScreenH = if ($null -ne $p.Value.ScreenH) { [int]$p.Value.ScreenH } else { 0 }
                }
            }
        }
    } catch {}
}
function Save-Config {
    $obj = [ordered]@{
        Hotkeys  = [ordered]@{
            Sell = @{ Vk = $script:Config.Hotkeys.Sell.Vk; Name = $script:Config.Hotkeys.Sell.Name }
            Stop = @{ Vk = $script:Config.Hotkeys.Stop.Vk; Name = $script:Config.Hotkeys.Stop.Name }
            Show = @{ Vk = $script:Config.Hotkeys.Show.Vk; Name = $script:Config.Hotkeys.Show.Name }
        }
        Delays   = [ordered]@{}
        Settings = [ordered]@{
            ShowHintOnHide = $script:Config.Settings.ShowHintOnHide
            StatusPos      = $script:Config.Settings.StatusPos
        }
        Points   = [ordered]@{}
        Screen   = @{ W = $script:Config.Screen.W; H = $script:Config.Screen.H }
    }
    foreach ($k in "s1", "s2", "s3", "s4", "s5", "s6") {
        $obj.Delays[$k] = @{ Min = $script:Config.Delays.$k.Min; Max = $script:Config.Delays.$k.Max }
    }
    foreach ($id in $script:Config.Points.Keys) {
        $p = $script:Config.Points[$id]
        $obj.Points[$id] = @{ X = $p.X; Y = $p.Y; RangeX = $p.RangeX; RangeY = $p.RangeY; ScreenW = $p.ScreenW; ScreenH = $p.ScreenH }
    }
    $obj | ConvertTo-Json -Depth 8 | Out-File -FilePath $script:ConfigPath -Encoding UTF8
}

Load-Config
$script:Config.Screen.W = [int][System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Width
$script:Config.Screen.H = [int][System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Height
#endregion

#region ---------- 6. 鼠标锁 ----------
function Lock-MouseAt([int]$x, [int]$y) {
    [Native]::ClipCursorToRect($x - 1, $y - 1, $x + 1, $y + 1) | Out-Null
}
function Unlock-Mouse {
    [Native]::ClipCursorRelease()
}
#endregion

#region ---------- 7. 状态机 ----------
$script:State           = "Idle"
$script:StepIndex       = 0
$script:StepTimer       = $null
$script:LastStepTime    = 0
$script:LastHotkeyTime  = 0
$script:StatusWindow    = $null
$script:MainWindow      = $null
$script:HintWindow      = $null
$script:HintTimer       = $null
$script:TargetHwnd      = [IntPtr]::Zero
$script:FocusWarned     = $false
$script:RunStartTime    = $null
$script:SoldCount       = 0
$script:LastRoundTimeStr = "0"

function Update-StatusIndicators {
    if ($script:StatusWindow) {
        $dot = $script:StatusWindow.FindName("StatusDot")
        if ($dot) {
            $color = switch ($script:State) {
                "Running" { "#4CAF50" }
                "Stopped" { "#E57373" }
                default   { "#4A5060" }
            }
            $dot.Fill = New-Brush $color
            $dot.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
            $dot.Opacity = 1
            if ($script:State -eq "Running") {
                $anim = New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, 0.3, [TimeSpan]::FromMilliseconds(750))
                $anim.AutoReverse = $true
                $anim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
                $dot.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $anim)
            }
        }
    }
    Update-StartButton
}

function Update-StartButton {
    $btn = $script:MainWindow.FindName("BtnStart")
    if (-not $btn) { return }
    $breath = $script:MainWindow.FindName("BreathDot")
    if ($script:State -eq "Running") {
        $btn.Content = "停止售卖"
        $btn.Style = $script:MainWindow.FindResource("DangerButton")
        if ($breath) {
            $breath.Visibility = "Visible"
            $anim = New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, 0.3, [TimeSpan]::FromMilliseconds(750))
            $anim.AutoReverse = $true
            $anim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
            $breath.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $anim)
        }
    } else {
        $btn.Content = "启动售卖"
        $btn.Style = $script:MainWindow.FindResource("PrimaryButton")
        if ($breath) {
            $breath.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
            $breath.Visibility = "Collapsed"
        }
    }
}

function Invoke-SellStep([int]$idx) {
    $def = $script:StepDefs[$idx]
    if ($def.Type -eq "key") {
        $keys = $def.VkList
        if ($keys.Count -eq 2 -and $keys[0] -eq 0x12) {
            [Native]::KeyDown([uint16]$keys[0]); Start-Sleep -Milliseconds 50
            [Native]::KeyDown([uint16]$keys[1]); Start-Sleep -Milliseconds 60
            [Native]::KeyUp([uint16]$keys[1]);   Start-Sleep -Milliseconds 20
            [Native]::KeyUp([uint16]$keys[0])
        } else {
            foreach ($vk in $keys) {
                [Native]::KeyDown([uint16]$vk); Start-Sleep -Milliseconds 20
                [Native]::KeyUp([uint16]$vk);   Start-Sleep -Milliseconds 30
            }
        }
    }
    elseif ($def.Type -eq "click") {
        $p = $script:Config.Points[$def.Id]
        if (-not $p) { return }
        $rx = if ($p.RangeX -gt 0) { $p.RangeX } else { 0 }
        $ry = if ($p.RangeY -gt 0) { $p.RangeY } else { 0 }
        $x = $p.X + $(if ($rx -gt 0) { $script:rng.Next(-$rx, $rx + 1) } else { 0 })
        $y = $p.Y + $(if ($ry -gt 0) { $script:rng.Next(-$ry, $ry + 1) } else { 0 })

        Unlock-Mouse
        [Native]::SetCursorPos($x, $y) | Out-Null
        Lock-MouseAt $x $y                 # 移动后立刻死锁，覆盖全流程
        Start-Sleep -Milliseconds 40
        [Native]::MouseDown(); Start-Sleep -Milliseconds 20
        [Native]::MouseUp()
    }
}

function Start-SellSequence {
    if ($script:State -eq "Running") { return }
    $missing = @()
    foreach ($d in $script:StepDefs) {
        if ($d.Type -eq "click" -and -not $script:Config.Points.ContainsKey($d.Id)) {
            $missing += $d.Label
        }
    }
    if ($missing.Count -gt 0) { Show-Toast "请先配置坐标"; return }

    $script:TargetHwnd = [Native]::GetForegroundWindow()
    $script:FocusWarned = $false
    $script:StepIndex = 0
    $script:State = "Running"
    $script:LastStepTime = [Environment]::TickCount
    $script:RunStartTime = [DateTime]::Now

    # 起手立即锁死人类鼠标
    $pt = New-Object Native+POINT
    [Native]::GetCursorPos([ref]$pt) | Out-Null
    Lock-MouseAt $pt.X $pt.Y

    Update-StatusIndicators
    $script:StepTimer.Start()
}

function Stop-SellSequence([bool]$success = $false) {
    Unlock-Mouse

    if ($success) {
        $script:SoldCount++
        if ($script:RunStartTime) {
            $el = [DateTime]::Now - $script:RunStartTime
            $script:LastRoundTimeStr = [string][math]::Floor($el.TotalMilliseconds)
        }
    } else {
        $script:LastRoundTimeStr = "0"
    }
    $script:State = "Idle"
    $script:StepIndex = 0
    $script:FocusWarned = $false
    $script:RunStartTime = $null
    if ($script:StepTimer) { $script:StepTimer.Stop() }
    Update-StatusIndicators
    Update-StatusWindowText
}

function Update-StatusWindowText {
    if (-not $script:StatusWindow) { return }
    $t = $script:StatusWindow.FindName("StatRunTime")
    $c = $script:StatusWindow.FindName("StatSoldCount")
    if ($t) { $t.Text = $script:LastRoundTimeStr }
    if ($c) { $c.Text = "$($script:SoldCount) 次" }
}

function On-StepTimerTick {
    try {
        if ($script:State -ne "Running") { return }
        $now = [Environment]::TickCount
        $wait = 0
        if ($script:StepIndex -eq 0) {
            if (Test-KeyDown $script:Config.Hotkeys.Sell.Vk) { $script:LastStepTime = $now; return }
            $curFg = [Native]::GetForegroundWindow()
            if ($script:TargetHwnd -ne [IntPtr]::Zero -and $curFg -ne $script:TargetHwnd) {
                if (-not $script:FocusWarned) { Show-Toast "请先点一下游戏窗口"; $script:FocusWarned = $true }
                $script:LastStepTime = $now
                return
            }
            $script:FocusWarned = $false
            $wait = 150
        }
        $prevIdx = $script:StepIndex - 1
        if ($prevIdx -ge 0) {
            $prevId = $script:StepDefs[$prevIdx].Id
            $d = $script:Config.Delays.$prevId
            if ($d) { $wait = Get-RandomDelay $d.Min $d.Max }
        }
        if (($now - $script:LastStepTime) -lt $wait) { return }

        Invoke-SellStep $script:StepIndex
        $script:LastStepTime = [Environment]::TickCount
        $script:StepIndex++
        if ($script:StepIndex -ge $script:StepDefs.Count) {
            Stop-SellSequence -success $true
        }
    } catch {
        Stop-SellSequence
    }
}
#endregion

#region ---------- 8. UI XAML ----------
$xamlMain = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="麟枢 · 三角洲交易行助手" Width="860" Height="700"
        WindowStartupLocation="CenterScreen"
        Background="#0F1115" Foreground="#E4E7EC"
        FontFamily="Microsoft YaHei UI, Microsoft YaHei"
        ResizeMode="NoResize" Topmost="True"
        WindowStyle="None" AllowsTransparency="False">

    <Window.Resources>
        <SolidColorBrush x:Key="BgMain"        Color="#0F1115"/>
        <SolidColorBrush x:Key="BgPanel"       Color="#1A1D24"/>
        <SolidColorBrush x:Key="BgInput"       Color="#252932"/>
        <SolidColorBrush x:Key="BgHeader"      Color="#14171D"/>
        <SolidColorBrush x:Key="BgRowHover"    Color="#1E222B"/>
        <SolidColorBrush x:Key="BorderDefault" Color="#2A2E38"/>
        <SolidColorBrush x:Key="BorderInput"   Color="#3A3F4B"/>
        <SolidColorBrush x:Key="BorderFocus"   Color="#4F8EF7"/>
        <SolidColorBrush x:Key="AccentBlue"    Color="#4F8EF7"/>
        <SolidColorBrush x:Key="AccentGreen"   Color="#2E7D32"/>
        <SolidColorBrush x:Key="AccentRed"     Color="#C0392B"/>
        <SolidColorBrush x:Key="TextPrimary"   Color="#FFFFFF"/>
        <SolidColorBrush x:Key="TextBody"      Color="#E4E7EC"/>
        <SolidColorBrush x:Key="TextSecondary" Color="#C8CDD8"/>
        <SolidColorBrush x:Key="TextMuted"     Color="#7A8194"/>
        <SolidColorBrush x:Key="TextDim"       Color="#5C6270"/>
        <SolidColorBrush x:Key="TextFaint"     Color="#4A5060"/>
        <SolidColorBrush x:Key="TextTab"       Color="#8A90A0"/>
        <SolidColorBrush x:Key="AccentAmber"   Color="#F5C542"/>
        <SolidColorBrush x:Key="Divider"       Color="#22262E"/>

        <FontFamily x:Key="FontUI">Microsoft YaHei UI, Microsoft YaHei</FontFamily>
        <FontFamily x:Key="FontMono">Cascadia Mono, Consolas</FontFamily>

        <Style x:Key="PrimaryButton" TargetType="Button">
            <Setter Property="Foreground" Value="#FFFFFF"/>
            <Setter Property="Background" Value="#2E7D32"/>
            <Setter Property="Height" Value="40"/>
            <Setter Property="MinWidth" Value="160"/>
            <Setter Property="Padding" Value="24,0"/>
            <Setter Property="FontSize" Value="15"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="BorderBrush" Value="#2E7D32"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="#2E7D32" CornerRadius="6"
                                BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Trigger.EnterActions>
                                    <BeginStoryboard>
                                        <Storyboard>
                                            <ColorAnimation Storyboard.TargetName="bd"
                                                Storyboard.TargetProperty="(Border.Background).(SolidColorBrush.Color)"
                                                To="#388E3C" Duration="0:0:0.15"/>
                                        </Storyboard>
                                    </BeginStoryboard>
                                </Trigger.EnterActions>
                                <Trigger.ExitActions>
                                    <BeginStoryboard>
                                        <Storyboard>
                                            <ColorAnimation Storyboard.TargetName="bd"
                                                Storyboard.TargetProperty="(Border.Background).(SolidColorBrush.Color)"
                                                To="#2E7D32" Duration="0:0:0.15"/>
                                        </Storyboard>
                                    </BeginStoryboard>
                                </Trigger.ExitActions>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#1B5E20"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="DangerButton" TargetType="Button">
            <Setter Property="Foreground" Value="#E57373"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Height" Value="40"/>
            <Setter Property="MinWidth" Value="160"/>
            <Setter Property="Padding" Value="24,0"/>
            <Setter Property="FontSize" Value="15"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="Transparent" CornerRadius="6"
                                BorderBrush="#C0392B" BorderThickness="1"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#2A1614"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SecondaryButton" TargetType="Button">
            <Setter Property="Foreground" Value="#C8CDD8"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Height" Value="40"/>
            <Setter Property="MinWidth" Value="130"/>
            <Setter Property="Padding" Value="20,0"/>
            <Setter Property="FontSize" Value="15"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="Transparent" CornerRadius="6"
                                BorderBrush="#3A3F4B" BorderThickness="1"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#252932"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SecondaryButtonSmall" TargetType="Button" BasedOn="{StaticResource SecondaryButton}">
            <Setter Property="Height" Value="32"/>
            <Setter Property="MinWidth" Value="0"/>
            <Setter Property="Padding" Value="14,0"/>
            <Setter Property="FontSize" Value="13"/>
        </Style>

        <Style x:Key="BadgeButton" TargetType="Button">
            <Setter Property="Foreground" Value="#7A8194"/>
            <Setter Property="Background" Value="#2C313A"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="Padding" Value="8,4"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="4"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#3A4048"/>
                                <Setter Property="Foreground" Value="#C8CDD8"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="KbdButton" TargetType="Button">
            <Setter Property="Foreground" Value="#E4E7EC"/>
            <Setter Property="Background" Value="#2C313A"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Padding" Value="14,4"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="MinWidth" Value="80"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Background="{TemplateBinding Background}" CornerRadius="4"
                                BorderBrush="#1A1D24" BorderThickness="0,0,0,2"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="NumberBox" TargetType="TextBox">
            <Setter Property="Background" Value="#252932"/>
            <Setter Property="Foreground" Value="#C8CDD8"/>
            <Setter Property="BorderBrush" Value="#3A3F4B"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="4,4"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="HorizontalContentAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="4"
                                BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
                            <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsFocused" Value="True">
                                <Setter TargetName="bd" Property="BorderBrush" Value="#4F8EF7"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="TabRadio" TargetType="RadioButton">
            <Setter Property="Foreground" Value="#8A90A0"/>
            <Setter Property="FontSize" Value="16"/>
            <Setter Property="FontWeight" Value="Medium"/>
            <Setter Property="Padding" Value="20,14"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="RadioButton">
                        <Grid>
                            <Border x:Name="bd" Background="Transparent" BorderThickness="0,0,0,2"
                                    BorderBrush="Transparent" Padding="{TemplateBinding Padding}">
                                <ContentPresenter ContentSource="Content" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Border>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="bd" Property="BorderBrush" Value="#4F8EF7"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter Property="Foreground" Value="#C8CDD8"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="PosRadio" TargetType="RadioButton">
            <Setter Property="Width" Value="48"/>
            <Setter Property="Height" Value="48"/>
            <Setter Property="Margin" Value="0,0,12,0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="RadioButton">
                        <Border x:Name="bd" Background="#1A1D24" CornerRadius="6"
                                BorderBrush="#3A3F4B" BorderThickness="1">
                            <Grid>
                                <Rectangle x:Name="dot" Width="8" Height="8" Fill="#5C6270"
                                           HorizontalAlignment="Left" VerticalAlignment="Top" Margin="6"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="Tag" Value="TL">
                                <Setter TargetName="dot" Property="HorizontalAlignment" Value="Left"/>
                                <Setter TargetName="dot" Property="VerticalAlignment" Value="Top"/>
                            </Trigger>
                            <Trigger Property="Tag" Value="TR">
                                <Setter TargetName="dot" Property="HorizontalAlignment" Value="Right"/>
                                <Setter TargetName="dot" Property="VerticalAlignment" Value="Top"/>
                            </Trigger>
                            <Trigger Property="Tag" Value="BL">
                                <Setter TargetName="dot" Property="HorizontalAlignment" Value="Left"/>
                                <Setter TargetName="dot" Property="VerticalAlignment" Value="Bottom"/>
                            </Trigger>
                            <Trigger Property="Tag" Value="BR">
                                <Setter TargetName="dot" Property="HorizontalAlignment" Value="Right"/>
                                <Setter TargetName="dot" Property="VerticalAlignment" Value="Bottom"/>
                            </Trigger>
                            <Trigger Property="Tag" Value="C">
                                <Setter TargetName="dot" Property="HorizontalAlignment" Value="Center"/>
                                <Setter TargetName="dot" Property="VerticalAlignment" Value="Center"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="bd" Property="BorderBrush" Value="#4F8EF7"/>
                                <Setter TargetName="bd" Property="Effect">
                                    <Setter.Value>
                                        <DropShadowEffect Color="#4F8EF7" BlurRadius="10" ShadowDepth="0" Opacity="0.7"/>
                                    </Setter.Value>
                                </Setter>
                                <Setter TargetName="dot" Property="Fill" Value="#4F8EF7"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ModernCheckBox" TargetType="CheckBox">
            <Setter Property="Foreground" Value="#7A8194"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Border x:Name="box" Width="16" Height="16" CornerRadius="3"
                                    Background="#252932" BorderBrush="#3A3F4B" BorderThickness="1"
                                    VerticalAlignment="Center" Margin="0,0,10,0">
                                <Path x:Name="check" Data="M 2 6 L 5 9 L 11 3" Stroke="#FFFFFF" StrokeThickness="2"
                                      Visibility="Collapsed" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Border>
                            <ContentPresenter VerticalAlignment="Center"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="box" Property="Background" Value="#4F8EF7"/>
                                <Setter TargetName="box" Property="BorderBrush" Value="#4F8EF7"/>
                                <Setter TargetName="check" Property="Visibility" Value="Visible"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="CloseButton" TargetType="Button">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Width" Value="36"/>
            <Setter Property="Height" Value="36"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="Transparent" CornerRadius="6">
                            <Path x:Name="ico"
                                  Data="M 5,5 L 15,15 M 15,5 L 5,15"
                                  Stroke="#A0A6B4" StrokeThickness="2"
                                  StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                                  HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#3D1F1C"/>
                                <Setter TargetName="ico" Property="Stroke" Value="#E57373"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Border BorderBrush="#2A2E38" BorderThickness="1" Background="#0F1115">
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <Grid x:Name="HeaderBar" Grid.Row="0" Margin="24,20,32,0" Background="Transparent">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <StackPanel Grid.Column="0">
                    <TextBlock Text="麟枢" FontSize="28" FontWeight="SemiBold" Foreground="#7FB8FF"/>
                    <TextBlock Text="一件上架交易行" FontSize="14" Foreground="#7A8194" Margin="0,4,0,0"/>
                </StackPanel>

                <Button Grid.Column="1" x:Name="BtnCloseMain" Style="{StaticResource CloseButton}"
                        VerticalAlignment="Top" ToolTip="退出程序" Margin="0,0,8,0"/>
            </Grid>

            <Border Grid.Row="1" Margin="24,18,32,0" BorderBrush="#22262E" BorderThickness="0,0,0,1">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" Orientation="Horizontal">
                        <RadioButton x:Name="TabFlow" Content="上架流程" GroupName="MainTab"
                                     IsChecked="True" Style="{StaticResource TabRadio}"/>
                        <RadioButton x:Name="TabSettings" Content="设置" GroupName="MainTab"
                                     Style="{StaticResource TabRadio}"/>
                    </StackPanel>

                    <Button Grid.Column="2" x:Name="BtnAddScheme" Content="+"
                            Width="36" Height="32" Margin="0,0,8,8"
                            Style="{StaticResource SecondaryButtonSmall}"
                            FontSize="18" VerticalAlignment="Bottom"
                            ToolTip="新增售卖方案（即将推出）"/>
                </Grid>
            </Border>

            <Grid Grid.Row="2" Margin="24,20,32,14">

                <Grid x:Name="PanelFlow">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <Grid Grid.Row="0" Margin="0,0,0,14">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Border Width="4" Height="16" Background="#4F8EF7" CornerRadius="2"
                                    VerticalAlignment="Center" Margin="0,0,10,0"/>
                            <TextBlock Text="操作流程配置" FontSize="15" FontWeight="SemiBold"
                                       Foreground="#C8CDD8" VerticalAlignment="Center"/>
                        </StackPanel>
                        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtScreen" FontSize="13" Foreground="#5C6270"
                                       VerticalAlignment="Center" Margin="0,0,14,0"/>
                            <Button x:Name="BtnPickup" Content="⌖  一键可视化配置坐标"
                                    Style="{StaticResource SecondaryButtonSmall}"/>
                        </StackPanel>
                    </Grid>

                    <Border Grid.Row="1" Background="#1A1D24" CornerRadius="8"
                            BorderBrush="#2A2E38" BorderThickness="1">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="40"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>

                            <Border Grid.Row="0" Background="#14171D" CornerRadius="8,8,0,0"
                                    BorderBrush="#22262E" BorderThickness="0,0,0,1">
                                <Grid Margin="18,0,18,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="130"/>
                                        <ColumnDefinition Width="55"/>
                                        <ColumnDefinition Width="55"/>
                                        <ColumnDefinition Width="150"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="步骤名" FontSize="13" Foreground="#5C6270" VerticalAlignment="Center"/>
                                    <TextBlock Grid.Column="1" Text="坐标" FontSize="13" Foreground="#5C6270" VerticalAlignment="Center"/>
                                    <TextBlock Grid.Column="2" Text="X 范围" FontSize="13" Foreground="#5C6270" VerticalAlignment="Center"/>
                                    <TextBlock Grid.Column="3" Text="Y 范围" FontSize="13" Foreground="#5C6270" VerticalAlignment="Center"/>
                                    <TextBlock Grid.Column="4" Text="延迟范围 (ms)" FontSize="13" Foreground="#5C6270" VerticalAlignment="Center"/>
                                </Grid>
                            </Border>

                            <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                                <StackPanel x:Name="PointList"/>
                            </ScrollViewer>
                        </Grid>
                    </Border>

                    <TextBlock Grid.Row="2" Text="提示：小窗显示时售卖按键生效。更多快捷键、位置及此处的配置可在【设置】页自定义。"
                               FontSize="12" Foreground="#5C6270" Margin="0,12,0,0"/>
                </Grid>

                <Grid x:Name="PanelSettings" Visibility="Collapsed">
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel>
                            <Grid Margin="0,0,0,14">
                                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                    <Border Width="4" Height="16" Background="#4F8EF7" CornerRadius="2"
                                            VerticalAlignment="Center" Margin="0,0,10,0"/>
                                    <TextBlock Text="按键绑定" FontSize="15" FontWeight="SemiBold"
                                               Foreground="#C8CDD8" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Grid>

                            <Border Height="56" Background="#1A1D24" CornerRadius="6"
                                    Margin="0,0,0,8" BorderBrush="#22262E" BorderThickness="1">
                                <Grid Margin="18,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="售卖 / 执行" FontSize="15"
                                               Foreground="#C8CDD8" VerticalAlignment="Center"/>
                                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                        <Button x:Name="BtnSellKey" Style="{StaticResource KbdButton}"/>
                                        <Button x:Name="BtnSellBind" Content="重新绑定"
                                                Style="{StaticResource SecondaryButtonSmall}" Margin="12,0,0,0"/>
                                    </StackPanel>
                                </Grid>
                            </Border>

                            <Border Height="56" Background="#1A1D24" CornerRadius="6"
                                    Margin="0,0,0,8" BorderBrush="#22262E" BorderThickness="1">
                                <Grid Margin="18,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="紧急停止" FontSize="15"
                                               Foreground="#C8CDD8" VerticalAlignment="Center"/>
                                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                        <Button x:Name="BtnStopKey" Style="{StaticResource KbdButton}"/>
                                        <Button x:Name="BtnStopBind" Content="重新绑定"
                                                Style="{StaticResource SecondaryButtonSmall}" Margin="12,0,0,0"/>
                                    </StackPanel>
                                </Grid>
                            </Border>

                            <Border Height="56" Background="#1A1D24" CornerRadius="6"
                                    Margin="0,0,0,8" BorderBrush="#22262E" BorderThickness="1">
                                <Grid Margin="18,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="唤起小窗" FontSize="15"
                                               Foreground="#C8CDD8" VerticalAlignment="Center"/>
                                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                        <Button x:Name="BtnShowKey" Style="{StaticResource KbdButton}"/>
                                        <Button x:Name="BtnShowBind" Content="重新绑定"
                                                Style="{StaticResource SecondaryButtonSmall}" Margin="12,0,0,0"/>
                                    </StackPanel>
                                </Grid>
                            </Border>

                            <TextBlock Text="提示：将【售卖】与【紧急停止】绑定为同一按键，即可实现「按一下启动、再按一下立即停止」的切换模式。"
                                       FontSize="12" Foreground="#5C6270" Margin="0,0,0,22" TextWrapping="Wrap"/>

                            <Grid Margin="0,0,0,14">
                                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                    <Border Width="4" Height="16" Background="#4F8EF7" CornerRadius="2"
                                            VerticalAlignment="Center" Margin="0,0,10,0"/>
                                    <TextBlock Text="小窗显示位置" FontSize="15" FontWeight="SemiBold"
                                               Foreground="#C8CDD8" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Grid>

                            <Border Background="#1A1D24" CornerRadius="6" Padding="18"
                                    BorderBrush="#22262E" BorderThickness="1" Margin="0,0,0,22">
                                <StackPanel Orientation="Horizontal">
                                    <RadioButton x:Name="RbTopLeft" Tag="TL" GroupName="StatusPos"
                                                 Style="{StaticResource PosRadio}" ToolTip="左上角"/>
                                    <RadioButton x:Name="RbTopRight" Tag="TR" GroupName="StatusPos"
                                                 Style="{StaticResource PosRadio}" ToolTip="右上角"/>
                                    <RadioButton x:Name="RbCenter" Tag="C" GroupName="StatusPos"
                                                 Style="{StaticResource PosRadio}" ToolTip="屏幕居中"/>
                                    <RadioButton x:Name="RbBottomLeft" Tag="BL" GroupName="StatusPos"
                                                 Style="{StaticResource PosRadio}" ToolTip="左下角"/>
                                    <RadioButton x:Name="RbBottomRight" Tag="BR" GroupName="StatusPos"
                                                 Style="{StaticResource PosRadio}" ToolTip="右下角"/>
                                </StackPanel>
                            </Border>

                            <CheckBox x:Name="ChkShowHint"
                                      Content="收起小窗时，在屏幕中央提示唤出按键"
                                      Style="{StaticResource ModernCheckBox}"/>
                        </StackPanel>
                    </ScrollViewer>
                </Grid>
            </Grid>

            <Grid Grid.Row="3" Margin="24,0,32,16">
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                    <Button x:Name="BtnSave" Content="保存配置"
                            Style="{StaticResource SecondaryButton}" Margin="0,0,14,0"/>
                    <Ellipse x:Name="BreathDot" Width="8" Height="8" Fill="#4CAF50"
                             VerticalAlignment="Center" Margin="0,0,10,0" Visibility="Collapsed"/>
                    <Button x:Name="BtnStart" Content="启动售卖" Style="{StaticResource PrimaryButton}"/>
                </StackPanel>
            </Grid>
        </Grid>
    </Border>
</Window>
"@

$xamlModeSelect = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="选择拾取模式" Width="400" Height="280"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize">
    <Border Background="#1A1D24" CornerRadius="8" BorderBrush="#2A2E38" BorderThickness="1">
        <Border.Effect><DropShadowEffect BlurRadius="24" ShadowDepth="4" Opacity="0.6" Color="Black"/></Border.Effect>
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="46"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="60"/>
            </Grid.RowDefinitions>

            <Grid Grid.Row="0">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="20,0,0,0">
                    <Border Width="4" Height="16" Background="#4F8EF7" CornerRadius="2" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <TextBlock Text="请选择拾取模式" FontSize="15" FontWeight="SemiBold" Foreground="#FFFFFF" VerticalAlignment="Center"/>
                </StackPanel>
            </Grid>
            <Border Grid.Row="0" Height="1" Background="#22262E" VerticalAlignment="Bottom"/>

            <StackPanel Grid.Row="1" Margin="20,16,20,0">
                <Button x:Name="BtnModeExact" Height="64" Margin="0,0,0,12" Background="#252932" BorderBrush="#3A3F4B" BorderThickness="1" Cursor="Hand">
                    <Button.Template>
                        <ControlTemplate TargetType="Button">
                            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="6" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
                                <StackPanel Margin="16,0" VerticalAlignment="Center">
                                    <TextBlock Text="精准拾取模式 (极简操作)" FontSize="15" FontWeight="SemiBold" Foreground="#E4E7EC"/>
                                    <TextBlock Text="只记录鼠标中心坐标，范围强制清零。适合怕麻烦、追求速度的用户。" FontSize="13" Foreground="#7A8194" Margin="0,4,0,0"/>
                                </StackPanel>
                            </Border>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="BorderBrush" Value="#4F8EF7"/><Setter TargetName="bd" Property="Background" Value="#2A2E38"/></Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Button.Template>
                </Button>

                <Button x:Name="BtnModeRange" Height="64" Background="#252932" BorderBrush="#3A3F4B" BorderThickness="1" Cursor="Hand">
                    <Button.Template>
                        <ControlTemplate TargetType="Button">
                            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="6" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
                                <StackPanel Margin="16,0" VerticalAlignment="Center">
                                    <TextBlock Text="范围拾取模式 (安全防误判)" FontSize="15" FontWeight="SemiBold" Foreground="#E4E7EC"/>
                                    <TextBlock Text="可视化框选随机点击范围，模拟真人操作更安全。" FontSize="13" Foreground="#7A8194" Margin="0,4,0,0"/>
                                </StackPanel>
                            </Border>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="BorderBrush" Value="#4F8EF7"/><Setter TargetName="bd" Property="Background" Value="#2A2E38"/></Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Button.Template>
                </Button>
            </StackPanel>

            <Button x:Name="BtnModeCancel" Content="取消" HorizontalAlignment="Center" VerticalAlignment="Center" Grid.Row="2" Width="100" Height="32" Background="Transparent" Foreground="#7A8194" BorderThickness="1" BorderBrush="#3A3F4B" Cursor="Hand">
                <Button.Template>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="6" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Background" Value="#252932"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Button.Template>
            </Button>
        </Grid>
    </Border>
</Window>
"@

$xamlOverlay = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="调整范围" WindowStyle="None" AllowsTransparency="True"
        Background="#01000000" Topmost="True" ShowInTaskbar="False"
        WindowState="Normal" Cursor="SizeAll">
    <Canvas x:Name="OverlayCanvas">
        <Border x:Name="RangeBox" Background="#251E88E5" BorderBrush="#4F8EF7" BorderThickness="2" Width="80" Height="80">
            <Grid>
                <Path Data="M -10,0 L 10,0 M 0,-10 L 0,10" Stroke="White" StrokeThickness="1.5" Opacity="0.9" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                <Ellipse Width="4" Height="4" Fill="#FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Grid>
        </Border>

        <Border x:Name="TipsBox" Background="#F01A1D24" CornerRadius="8" BorderBrush="#3A3F4B" BorderThickness="1" Padding="24,20" Canvas.Left="30" Canvas.Top="30">
            <Border.Effect><DropShadowEffect BlurRadius="20" ShadowDepth="4" Opacity="0.6" Color="Black"/></Border.Effect>
            <StackPanel>
                <TextBlock Text="调整随机偏移范围" FontSize="18" FontWeight="SemiBold" Foreground="#FFFFFF"/>
                <TextBlock x:Name="TxtLiveRange" Text="当前偏移: X ±40, Y ±40" FontSize="16" Foreground="#4F8EF7" Margin="0,10,0,0" FontFamily="Cascadia Mono, Consolas"/>
                <TextBlock Text="操作说明：" FontSize="14" Foreground="#7A8194" Margin="0,14,0,6"/>
                <TextBlock Text="1. 按住【鼠标左键】可拖动框体位置。" FontSize="14" Foreground="#C8CDD8"/>
                <TextBlock Text="2. 滚动【鼠标滚轮】等比缩放大小。" FontSize="14" Foreground="#C8CDD8" Margin="0,6,0,0"/>
                <TextBlock Text="3. 【Shift+滚轮】调宽(X)，【Ctrl+滚轮】调高(Y)。" FontSize="14" Foreground="#F5C542" Margin="0,6,0,0"/>
                <TextBlock Text="4. 调整好后按【F9键】确认。" FontSize="14" Foreground="#4F8EF7" FontWeight="SemiBold" Margin="0,14,0,0"/>
                <TextBlock Text="5. 按【Esc键】取消本次拾取。" FontSize="14" Foreground="#7A8194" Margin="0,6,0,0"/>
            </StackPanel>
        </Border>
    </Canvas>
</Window>
"@

$xamlStatus = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="麟枢" Width="136" Height="200" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize" ShowActivated="False">
    <Border Background="#E61A1D24" CornerRadius="12" BorderBrush="#00000000" BorderThickness="0">
        <StackPanel Margin="14" VerticalAlignment="Center">
            <TextBlock Text="麟枢" FontSize="16" FontWeight="SemiBold" Foreground="#7FB8FF"
                       HorizontalAlignment="Center" FontFamily="Microsoft YaHei UI"/>
            <Ellipse x:Name="StatusDot" Width="14" Height="14" Fill="#4A5060"
                     Margin="0,10,0,10" HorizontalAlignment="Center"/>

            <Grid Margin="0,0,0,12">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0" HorizontalAlignment="Center">
                    <TextBlock Text="耗时(ms)" FontSize="10" Foreground="#5C6270" HorizontalAlignment="Center" Margin="0,0,0,2"/>
                    <TextBlock x:Name="StatRunTime" Text="0" FontSize="12" Foreground="#E4E7EC" FontFamily="Cascadia Mono, Consolas" HorizontalAlignment="Center"/>
                </StackPanel>
                <StackPanel Grid.Column="1" HorizontalAlignment="Center">
                    <TextBlock Text="已操作" FontSize="10" Foreground="#5C6270" HorizontalAlignment="Center" Margin="0,0,0,2"/>
                    <TextBlock x:Name="StatSoldCount" Text="0 次" FontSize="12" Foreground="#E4E7EC" FontFamily="Cascadia Mono, Consolas" HorizontalAlignment="Center"/>
                </StackPanel>
            </Grid>

            <StackPanel Orientation="Horizontal" HorizontalAlignment="Center">
                <Button x:Name="BtnCfg" Content="⚙" Width="44" Height="32" Margin="1" FontSize="15"
                        Background="#2C313A" Foreground="#C8CDD8" BorderThickness="0" Cursor="Hand">
                    <Button.Template>
                        <ControlTemplate TargetType="Button">
                            <Border Background="{TemplateBinding Background}" CornerRadius="6">
                                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Border>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True"><Setter Property="Background" Value="#3A4048"/></Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Button.Template>
                </Button>
                <Button x:Name="BtnMin" Content="—" Width="44" Height="32" Margin="1" FontSize="15"
                        Background="#2C313A" Foreground="#C8CDD8" BorderThickness="0" Cursor="Hand">
                    <Button.Template>
                        <ControlTemplate TargetType="Button">
                            <Border Background="{TemplateBinding Background}" CornerRadius="6">
                                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Border>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True"><Setter Property="Background" Value="#3A4048"/></Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Button.Template>
                </Button>
            </StackPanel>
        </StackPanel>
    </Border>
</Window>
"@

$xamlHint = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="麟枢" Width="380" Height="64" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize">
    <Border x:Name="HintBorder" Background="#F01A1D24" CornerRadius="10"
            BorderBrush="#3A3F4B" BorderThickness="1" Opacity="1">
        <Border.Effect><DropShadowEffect BlurRadius="16" ShadowDepth="2" Opacity="0.6" Color="Black"/></Border.Effect>
        <TextBlock x:Name="HintText" Text="已保存" Foreground="#F5C542" FontSize="14"
                   HorizontalAlignment="Center" VerticalAlignment="Center"
                   FontFamily="Microsoft YaHei UI" FontWeight="SemiBold"/>
    </Border>
</Window>
"@

$xamlPickup = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="麟枢 · 拾取" Width="380" Height="230"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" WindowStartupLocation="CenterScreen" ResizeMode="NoResize">
    <Border Background="#D91A1D24" CornerRadius="8" BorderBrush="#3A3F4B" BorderThickness="1">
        <Border.Effect><DropShadowEffect BlurRadius="24" ShadowDepth="4" Opacity="0.6" Color="Black"/></Border.Effect>
        <StackPanel>
            <Grid Height="44">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="20,0,0,0">
                    <Border Width="4" Height="16" Background="#4F8EF7" CornerRadius="2"
                            VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <TextBlock Text="麟枢 · 拾取" FontSize="14" FontWeight="SemiBold"
                               Foreground="#FFFFFF" VerticalAlignment="Center"/>
                </StackPanel>
                <Button x:Name="BtnPickupClose" Content="×"
                        HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,14,0"
                        Width="28" Height="28" FontSize="18"
                        Background="Transparent" Foreground="#7A8194" BorderThickness="0" Cursor="Hand">
                    <Button.Template>
                        <ControlTemplate TargetType="Button">
                            <Border x:Name="bd" Background="Transparent" CornerRadius="4">
                                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Border>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True">
                                    <Setter TargetName="bd" Property="Background" Value="#2A1614"/>
                                    <Setter Property="Foreground" Value="#E57373"/>
                                </Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Button.Template>
                </Button>
            </Grid>
            <Border Height="1" Background="#2A2E38"/>

            <StackPanel Margin="20,14">
                <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
                    <TextBlock x:Name="PickupStep" Text="步骤 1/5" FontSize="18" FontWeight="Bold"
                               Foreground="#4F8EF7" VerticalAlignment="Center"/>
                    <TextBlock Text="  ·  " FontSize="14" Foreground="#4A5060" VerticalAlignment="Center"/>
                    <TextBlock x:Name="PickupLabel" Text="点击上架按钮" FontSize="15"
                               Foreground="#FFFFFF" VerticalAlignment="Center"/>
                </StackPanel>

                <TextBlock x:Name="PickupPrompt" Text="鼠标移到目标位置"
                           FontSize="13" Foreground="#C8CDD8" TextWrapping="Wrap" Margin="0,0,0,12"/>

                <Border Background="#9914171D" CornerRadius="6" Padding="12,8"
                        BorderBrush="#2A2E38" BorderThickness="1">
                    <StackPanel>
                        <TextBlock Text="当前坐标" FontSize="11" Foreground="#5C6270" Margin="0,0,0,2"/>
                        <TextBlock x:Name="PickupCoord" Text="(-, -)"
                                   FontFamily="Cascadia Mono, Consolas" FontSize="14" Foreground="#A0A6B4"/>
                    </StackPanel>
                </Border>

                <TextBlock Text="按 F9 确认 · 按 Esc 取消" FontSize="13" Foreground="#4F8EF7" FontWeight="SemiBold"
                           HorizontalAlignment="Center" Margin="0,16,0,0"/>
            </StackPanel>
        </StackPanel>
    </Border>
</Window>
"@

$script:MainWindow   = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlMain)))
$script:StatusWindow = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlStatus)))
$script:HintWindow   = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlHint)))
#endregion

#region ---------- 9. UI 初始化 ----------
$script:StatusWindow.Add_IsVisibleChanged({ Register-AllHotkeys })

$script:StatusWindow.Add_MouseLeftButtonDown({ try { $script:StatusWindow.DragMove() } catch {} })
$script:MainWindow.FindName("HeaderBar").Add_MouseLeftButtonDown({
    param($s, $e)
    $ancestor = $e.OriginalSource
    while ($ancestor -and $ancestor -ne $s) {
        if ($ancestor -is [System.Windows.Controls.Button]) { return }
        try { $ancestor = [System.Windows.Media.VisualTreeHelper]::GetParent($ancestor) } catch { return }
    }
    try { $script:MainWindow.DragMove() } catch {}
})

$script:MainWindow.FindName("BtnCloseMain").Add_Click({ [System.Windows.Application]::Current.Shutdown() })

$script:HintTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:HintTimer.Interval = [TimeSpan]::FromMilliseconds(1300)
$script:HintTimer.Add_Tick({
    $script:HintTimer.Stop()
    try {
        $border = $script:HintWindow.FindName("HintBorder")
        $fadeOut = New-Object System.Windows.Media.Animation.DoubleAnimation(1, 0, [TimeSpan]::FromMilliseconds(300))
        $fadeOut.Add_Completed({ try { $script:HintWindow.Hide() } catch {} })
        $border.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fadeOut)
    } catch {}
})

function Show-Toast([string]$text, [int]$DurationMs = 1300) {
    if (-not $script:HintWindow) { return }
    try {
        if ($script:HintWindow.IsVisible) { $script:HintWindow.Hide() }
        $screenW = [System.Windows.SystemParameters]::PrimaryScreenWidth
        $screenH = [System.Windows.SystemParameters]::PrimaryScreenHeight
        $script:HintWindow.Left = ($screenW - 380) / 2
        $script:HintWindow.Top = ($screenH / 2) - 100
        $script:HintWindow.FindName("HintText").Text = $text
        $border = $script:HintWindow.FindName("HintBorder")
        $border.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
        $border.Opacity = 1
        $fadeIn = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, [TimeSpan]::FromMilliseconds(200))
        $border.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fadeIn)
        $script:HintWindow.Show()
        $script:HintTimer.Stop()
        $script:HintTimer.Interval = [TimeSpan]::FromMilliseconds($DurationMs)
        $script:HintTimer.Start()
    } catch {}
}

$script:StepTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:StepTimer.Interval = [TimeSpan]::FromMilliseconds(20)
$script:StepTimer.Add_Tick({ On-StepTimerTick })

function Show-Panel([string]$name) {
    $flow = $script:MainWindow.FindName("PanelFlow")
    $sett = $script:MainWindow.FindName("PanelSettings")
    $flow.Visibility = "Collapsed"
    $sett.Visibility = "Collapsed"
    $target = if ($name -eq "Settings") { $sett } else { $flow }
    $target.Visibility = "Visible"
    $anim = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, [TimeSpan]::FromMilliseconds(200))
    $target.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $anim)
}
$script:MainWindow.FindName("TabFlow").Add_Checked({ Show-Panel "Flow" })
$script:MainWindow.FindName("TabSettings").Add_Checked({ Show-Panel "Settings" })
$script:MainWindow.FindName("BtnAddScheme").Add_Click({ Show-Toast "更多方案（枪械售卖等）即将推出" })
#endregion

#region ---------- 10. 拾取（含坐标防归零修复）----------
function Show-RangeOverlay([int]$initX, [int]$initY) {
    $ow = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlOverlay)))

    $ow.WindowStartupLocation = "Manual"
    $ow.Left = 0
    $ow.Top  = 0
    $ow.Width  = [System.Windows.SystemParameters]::PrimaryScreenWidth
    $ow.Height = [System.Windows.SystemParameters]::PrimaryScreenHeight

    $box     = $ow.FindName("RangeBox")
    $tips    = $ow.FindName("TipsBox")
    $txtLive = $ow.FindName("TxtLiveRange")

    $script:curW = 80  # DIP
    $script:curH = 80  # DIP
    $script:cx   = 0   # DIP
    $script:cy   = 0   # DIP
    $script:dpiScaleX = 1.0
    $script:dpiScaleY = 1.0
    $script:winPhysX = 0
    $script:winPhysY = 0
    $script:isConfirmed = $false
    $script:isDragging  = $false
    $script:f9Held      = $true
    $script:escHeld     = $true

    $updatePos = {
        [System.Windows.Controls.Canvas]::SetLeft($box, $script:cx - ($script:curW / 2))
        [System.Windows.Controls.Canvas]::SetTop($box, $script:cy - ($script:curH / 2))
        $box.Width  = $script:curW
        $box.Height = $script:curH

        $rx = [math]::Round(($script:curW * $script:dpiScaleX) / 2)
        $ry = [math]::Round(($script:curH * $script:dpiScaleY) / 2)
        $txtLive.Text = "当前偏移: X ±$rx, Y ±$ry (物理像素)"
    }
    $updatePos.Invoke()

    $ow.Add_MouseLeftButtonDown({
        param($s, $e)
        $pt = $e.GetPosition($ow)
        $script:isDragging = $true
        $script:cx = $pt.X
        $script:cy = $pt.Y
        $updatePos.Invoke()
        $ow.CaptureMouse() | Out-Null
    })
    $ow.Add_MouseMove({
        param($s, $e)
        if ($script:isDragging) {
            $pt = $e.GetPosition($ow)
            $script:cx = $pt.X
            $script:cy = $pt.Y
            $updatePos.Invoke()
        }
    })
    $ow.Add_MouseLeftButtonUp({
        $script:isDragging = $false
        $ow.ReleaseMouseCapture()
    })
    $ow.Add_MouseWheel({
        param($s, $e)
        $mods = [System.Windows.Input.Keyboard]::Modifiers
        $delta = if ($e.Delta -gt 0) { 2 } else { -2 }
        if (($mods -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0) {
            $script:curW = [Math]::Max(4, $script:curW + ($delta * 2))
        } elseif (($mods -band [System.Windows.Input.ModifierKeys]::Control) -ne 0) {
            $script:curH = [Math]::Max(4, $script:curH + ($delta * 2))
        } else {
            $script:curW = [Math]::Max(4, $script:curW + $delta)
            $script:curH = [Math]::Max(4, $script:curH + $delta)
        }
        $updatePos.Invoke()
    })

    $script:overlayTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:overlayTimer.Interval = [TimeSpan]::FromMilliseconds(20)
    $script:overlayTimer.Add_Tick({
        $isF9Down  = ([Native]::GetAsyncKeyState(0x78) -band 0x8000) -ne 0
        $isEscDown = ([Native]::GetAsyncKeyState(0x1B) -band 0x8000) -ne 0
        if ($isF9Down -and -not $script:f9Held) {
            $script:isConfirmed = $true
            $script:overlayTimer.Stop()
            $ow.Close()
        }
        if ($isEscDown -and -not $script:escHeld) {
            $script:overlayTimer.Stop()
            $ow.Close()
        }
        $script:f9Held  = $isF9Down
        $script:escHeld = $isEscDown
    })

    $ow.Add_SourceInitialized({
        $ow.Activate()
        [System.Windows.Input.Keyboard]::Focus($ow)

        # 缓存左上角物理坐标，避免窗口关闭后再算 PointToScreen 变成 (0,0)
        $p0  = $ow.PointToScreen((New-Object System.Windows.Point(0, 0)))
        $p100 = $ow.PointToScreen((New-Object System.Windows.Point(100, 100)))
        $script:winPhysX = $p0.X
        $script:winPhysY = $p0.Y
        $script:dpiScaleX = ($p100.X - $p0.X) / 100.0
        $script:dpiScaleY = ($p100.Y - $p0.Y) / 100.0
        if ($script:dpiScaleX -le 0) { $script:dpiScaleX = 1.0 }
        if ($script:dpiScaleY -le 0) { $script:dpiScaleY = 1.0 }

        $pt = New-Object Native+POINT
        [Native]::GetCursorPos([ref]$pt) | Out-Null
        $dip = $ow.PointFromScreen((New-Object System.Windows.Point($pt.X, $pt.Y)))
        $script:cx = $dip.X
        $script:cy = $dip.Y
        $updatePos.Invoke()

        if (-not $script:RangeHintShown) {
            $script:RangeHintShown = $true
            Show-Toast "若拖动时游戏返回桌面：请将游戏设为「无边框全屏」" -DurationMs 6000
        }

        $script:overlayTimer.Start()
    })

    $ow.ShowDialog() | Out-Null
    $script:overlayTimer.Stop()

    if ($script:isConfirmed) {
        # 修复：此时窗口已关闭，用缓存的 winPhysX/Y 进行数学换算，不再直接调用 PointToScreen
        $physX = $script:winPhysX + $script:cx * $script:dpiScaleX
        $physY = $script:winPhysY + $script:cy * $script:dpiScaleY
        $physRangeX = [math]::Round(($script:curW * $script:dpiScaleX) / 2)
        $physRangeY = [math]::Round(($script:curH * $script:dpiScaleY) / 2)
        return @{
            X      = [int][math]::Round($physX)
            Y      = [int][math]::Round($physY)
            RangeX = [int]$physRangeX
            RangeY = [int]$physRangeY
        }
    }
    return $null
}

function Start-GuidedPickup([string]$mode) {
    $sw = $script:Config.Screen.W
    $sh = $script:Config.Screen.H
    $script:MainWindow.Hide()
    $clickSteps = @($script:StepDefs | Where-Object { $_.Type -eq "click" })
    $total = $clickSteps.Count
    $current = 0

    foreach ($def in $clickSteps) {
        $current++
        $pw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlPickup)))
        $pw.FindName("PickupStep").Text   = "步骤 $current/$total"
        $pw.FindName("PickupLabel").Text  = $def.Label
        $pw.FindName("PickupPrompt").Text = $def.Prompt
        $pw.FindName("PickupCoord").Text  = "(-, -)"

        $script:PickupResult = $null
        $script:PickupActive = $true

        $script:PickupTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:PickupTimer.Interval = [TimeSpan]::FromMilliseconds(30)
        $script:PickupTimer.Add_Tick({
            $pt = New-Object Native+POINT
            [Native]::GetCursorPos([ref]$pt) | Out-Null
            $pw.FindName("PickupCoord").Text = "($($pt.X), $($pt.Y))"
            if (Test-KeyDown 0x78) {
                $script:PickupResult = @{ X = $pt.X; Y = $pt.Y }
                $script:PickupTimer.Stop(); $pw.Close()
            } elseif (Test-KeyDown 0x1B) {
                $script:PickupTimer.Stop(); $script:PickupActive = $false; $pw.Close()
            }
        })
        $pw.FindName("BtnPickupClose").Add_Click({
            $script:PickupTimer.Stop(); $script:PickupActive = $false; $pw.Close()
        })

        Wait-KeyRelease 0x78
        $script:PickupTimer.Start()
        $pw.ShowDialog() | Out-Null
        $script:PickupTimer.Stop()

        if (-not $script:PickupActive) { break }

        if ($script:PickupResult) {
            $r = $script:PickupResult
            $oldRangeX = 0; $oldRangeY = 0
            if ($script:Config.Points.ContainsKey($def.Id)) {
                $oldRangeX = $script:Config.Points[$def.Id].RangeX
                $oldRangeY = $script:Config.Points[$def.Id].RangeY
            }

            $finalRx = 0
            $finalRy = 0
            if ($mode -eq "Range") {
                Start-Sleep -Milliseconds 100
                $rangeData = Show-RangeOverlay $r.X $r.Y
                if ($rangeData -eq $null) {
                    $finalRx = $oldRangeX
                    $finalRy = $oldRangeY
                } else {
                    $r.X = $rangeData.X
                    $r.Y = $rangeData.Y
                    $finalRx = $rangeData.RangeX
                    $finalRy = $rangeData.RangeY
                }
            }
            # Exact 模式：finalRx / finalRy 保持 0 —— 彻底清零

            $script:Config.Points[$def.Id] = @{
                X = $r.X; Y = $r.Y
                RangeX = $finalRx; RangeY = $finalRy
                ScreenW = $sw; ScreenH = $sh
            }
        }
    }

    $script:PickupActive = $false
    Save-Config
    $script:MainWindow.Show()
    Refresh-UI
}

function Show-ModeSelector {
    $mw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlModeSelect)))
    $mw.Owner = $script:MainWindow
    $script:MainWindow.Hide()
    $script:SelectedMode = ""

    $mw.FindName("BtnModeCancel").Add_Click({ $mw.Close() })
    $mw.FindName("BtnModeExact").Add_Click({ $script:SelectedMode = "Exact"; $mw.Close() })
    $mw.FindName("BtnModeRange").Add_Click({ $script:SelectedMode = "Range"; $mw.Close() })

    $mw.ShowDialog() | Out-Null

    if ($script:SelectedMode -ne "") {
        Start-GuidedPickup $script:SelectedMode
    } else {
        $script:MainWindow.Show()
    }
}
#endregion

#region ---------- 11. UI 刷新 / 读取 ----------
function Get-AllTextBoxes($element) {
    $result = @()
    if ($null -eq $element) { return $result }
    if ($element -is [System.Windows.Controls.TextBox]) { $result += $element; return $result }
    if ($element -is [System.Windows.Controls.Panel]) {
        foreach ($c in $element.Children) { $result += Get-AllTextBoxes $c }
    } elseif ($element -is [System.Windows.Controls.Border] -and $element.Child) {
        $result += Get-AllTextBoxes $element.Child
    }
    return $result
}

function Refresh-UI {
    $m = $script:MainWindow
    $m.FindName("BtnSellKey").Content = $script:Config.Hotkeys.Sell.Name
    $m.FindName("BtnStopKey").Content = $script:Config.Hotkeys.Stop.Name
    $m.FindName("BtnShowKey").Content = $script:Config.Hotkeys.Show.Name
    $m.FindName("ChkShowHint").IsChecked = $script:Config.Settings.ShowHintOnHide
    $m.FindName("TxtScreen").Text = "$($script:Config.Screen.W)×$($script:Config.Screen.H)"

    switch ($script:Config.Settings.StatusPos) {
        "TopRight"    { $m.FindName("RbTopRight").IsChecked    = $true }
        "TopLeft"     { $m.FindName("RbTopLeft").IsChecked     = $true }
        "BottomRight" { $m.FindName("RbBottomRight").IsChecked = $true }
        "BottomLeft"  { $m.FindName("RbBottomLeft").IsChecked  = $true }
        "Center"      { $m.FindName("RbCenter").IsChecked      = $true }
        default       { $m.FindName("RbTopRight").IsChecked    = $true }
    }

    $list = $m.FindName("PointList")
    $list.Children.Clear()

    foreach ($def in $script:StepDefs) {
        $row = New-Object System.Windows.Controls.Grid
        $row.Height = 48
        $row.Margin = [System.Windows.Thickness]::new(18, 0, 18, 0)

        foreach ($w in @("*", "130", "55", "55", "150")) {
            $cd = New-Object System.Windows.Controls.ColumnDefinition
            if ($w -eq "*") { $cd.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star) }
            else { $cd.Width = [System.Windows.GridLength]::new([double]$w) }
            $row.ColumnDefinitions.Add($cd)
        }

        $lbl = New-Object System.Windows.Controls.TextBlock
        $lbl.Text = $def.Label
        $lbl.FontSize = 14
        $lbl.Foreground = New-Brush "#C8CDD8"
        $lbl.VerticalAlignment = "Center"
        [System.Windows.Controls.Grid]::SetColumn($lbl, 0)
        $row.Children.Add($lbl) | Out-Null

        $coord = New-Object System.Windows.Controls.TextBlock
        $coord.FontFamily = New-Object System.Windows.Media.FontFamily("Cascadia Mono, Consolas")
        $coord.FontSize = 13
        $coord.VerticalAlignment = "Center"
        if ($def.Type -eq "key") {
            $coord.Text = "--"
            $coord.Foreground = New-Brush "#7A8194"
        } else {
            $p = $script:Config.Points[$def.Id]
            if ($p) {
                $coord.Text = "($($p.X), $($p.Y))"
                $coord.Foreground = New-Brush "#7A8194"
            } else {
                $coord.Text = "[未配置]"
                $coord.Foreground = New-Brush "#E57373"
            }
        }
        [System.Windows.Controls.Grid]::SetColumn($coord, 1)
        $row.Children.Add($coord) | Out-Null

        if ($def.Type -eq "click" -and $script:Config.Points.ContainsKey($def.Id)) {
            $btnRx = New-Object System.Windows.Controls.Button
            $btnRx.Content = "±$($script:Config.Points[$def.Id].RangeX)"
            $btnRx.Style = $m.FindResource("BadgeButton")
            $btnRx.Tag = $def.Id
            $btnRx.HorizontalAlignment = "Left"
            $btnRx.VerticalAlignment = "Center"
            $btnRx.Add_Click({
                param($s, $e)
                $p = $script:Config.Points[$s.Tag]
                $r = Show-RangeOverlay $p.X $p.Y
                if ($r) {
                    $script:Config.Points[$s.Tag].X = $r.X
                    $script:Config.Points[$s.Tag].Y = $r.Y
                    $script:Config.Points[$s.Tag].RangeX = $r.RangeX
                    $script:Config.Points[$s.Tag].RangeY = $r.RangeY
                    Save-Config; Refresh-UI
                }
            })
            [System.Windows.Controls.Grid]::SetColumn($btnRx, 2)
            $row.Children.Add($btnRx) | Out-Null

            $btnRy = New-Object System.Windows.Controls.Button
            $btnRy.Content = "±$($script:Config.Points[$def.Id].RangeY)"
            $btnRy.Style = $m.FindResource("BadgeButton")
            $btnRy.Tag = $def.Id
            $btnRy.HorizontalAlignment = "Left"
            $btnRy.VerticalAlignment = "Center"
            $btnRy.Add_Click({
                param($s, $e)
                $p = $script:Config.Points[$s.Tag]
                $r = Show-RangeOverlay $p.X $p.Y
                if ($r) {
                    $script:Config.Points[$s.Tag].X = $r.X
                    $script:Config.Points[$s.Tag].Y = $r.Y
                    $script:Config.Points[$s.Tag].RangeX = $r.RangeX
                    $script:Config.Points[$s.Tag].RangeY = $r.RangeY
                    Save-Config; Refresh-UI
                }
            })
            [System.Windows.Controls.Grid]::SetColumn($btnRy, 3)
            $row.Children.Add($btnRy) | Out-Null
        }

        if ($def.Id -ne "s7") {
            $spDelay = New-Object System.Windows.Controls.StackPanel
            $spDelay.Orientation = "Horizontal"
            $spDelay.VerticalAlignment = "Center"

            $tbMin = New-Object System.Windows.Controls.TextBox
            $tbMin.Width = 60; $tbMin.Text = $script:Config.Delays.($def.Id).Min
            $tbMin.Tag = "$($def.Id)_Min"; $tbMin.Style = $m.FindResource("NumberBox")

            $tilde = New-Object System.Windows.Controls.TextBlock
            $tilde.Text = "~"; $tilde.Foreground = New-Brush "#7A8194"
            $tilde.Margin = "8,0,8,0"; $tilde.VerticalAlignment = "Center"; $tilde.FontSize = 14

            $tbMax = New-Object System.Windows.Controls.TextBox
            $tbMax.Width = 60; $tbMax.Text = $script:Config.Delays.($def.Id).Max
            $tbMax.Tag = "$($def.Id)_Max"; $tbMax.Style = $m.FindResource("NumberBox")

            $spDelay.Children.Add($tbMin) | Out-Null
            $spDelay.Children.Add($tilde) | Out-Null
            $spDelay.Children.Add($tbMax) | Out-Null
            [System.Windows.Controls.Grid]::SetColumn($spDelay, 4)
            $row.Children.Add($spDelay) | Out-Null
        }

        $rowBorder = New-Object System.Windows.Controls.Border
        $rowBorder.BorderBrush = New-Brush "#22262E"
        $rowBorder.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
        $rowBorder.Background = [System.Windows.Media.Brushes]::Transparent
        $rowBorder.Child = $row
        $rowBorder.Add_MouseEnter({ $this.Background = New-Brush "#1E222B" })
        $rowBorder.Add_MouseLeave({ $this.Background = [System.Windows.Media.Brushes]::Transparent })
        $list.Children.Add($rowBorder) | Out-Null
    }
}

function Read-UI {
    $m = $script:MainWindow
    $script:Config.Settings.ShowHintOnHide = [bool]$m.FindName("ChkShowHint").IsChecked

    if     ($m.FindName("RbTopRight").IsChecked)    { $script:Config.Settings.StatusPos = "TopRight" }
    elseif ($m.FindName("RbTopLeft").IsChecked)     { $script:Config.Settings.StatusPos = "TopLeft" }
    elseif ($m.FindName("RbBottomRight").IsChecked) { $script:Config.Settings.StatusPos = "BottomRight" }
    elseif ($m.FindName("RbBottomLeft").IsChecked)  { $script:Config.Settings.StatusPos = "BottomLeft" }
    elseif ($m.FindName("RbCenter").IsChecked)      { $script:Config.Settings.StatusPos = "Center" }

    $list = $m.FindName("PointList")
    foreach ($rowBorder in $list.Children) {
        foreach ($tb in (Get-AllTextBoxes $rowBorder)) {
            if ($tb.Tag) {
                $parts = $tb.Tag -split "_"
                $id = $parts[0]; $typ = $parts[1]
                $val = 0
                if ([int]::TryParse($tb.Text, [ref]$val) -and $val -ge 0 -and $val -le 10000) {
                    if ($typ -eq "Min") { $script:Config.Delays.$id.Min = $val }
                    else                { $script:Config.Delays.$id.Max = $val }
                }
            }
        }
    }
    foreach ($k in "s1", "s2", "s3", "s4", "s5", "s6") {
        if ($script:Config.Delays.$k.Max -lt $script:Config.Delays.$k.Min) {
            $script:Config.Delays.$k.Max = $script:Config.Delays.$k.Min
        }
    }
    Save-Config
}

Refresh-UI
Update-StatusWindowText
Update-StatusIndicators
#endregion

#region ---------- 12. 热键系统（含同键切换）----------
$script:HwndSource = $null
$script:Hwnd = [IntPtr]::Zero

$script:HK_TOGGLE = 1
$script:HK_SELL   = 2
$script:HK_STOP   = 3
$script:HK_SHOW   = 4

function Invoke-ToggleHotkey {
    $now = [Environment]::TickCount
    if (($now - $script:LastHotkeyTime) -lt 300) { return }
    $script:LastHotkeyTime = $now
    if ($script:State -eq "Running") {
        Stop-SellSequence
    } else {
        Start-SellSequence
    }
}

function Register-AllHotkeys([switch]$UnregisterOnly) {
    if ($script:Hwnd -eq [IntPtr]::Zero) { return }
    foreach ($id in @($script:HK_TOGGLE, $script:HK_SELL, $script:HK_STOP, $script:HK_SHOW)) {
        [Native]::UnregisterHotKey($script:Hwnd, $id) | Out-Null
    }
    if ($UnregisterOnly) { return }

    [Native]::RegisterHotKey($script:Hwnd, $script:HK_SHOW, 0, [uint32]$script:Config.Hotkeys.Show.Vk) | Out-Null

    if ($script:StatusWindow -and $script:StatusWindow.IsVisible) {
        $sellVk = [uint32]$script:Config.Hotkeys.Sell.Vk
        $stopVk = [uint32]$script:Config.Hotkeys.Stop.Vk
        if ($sellVk -eq $stopVk) {
            [Native]::RegisterHotKey($script:Hwnd, $script:HK_TOGGLE, 0, $sellVk) | Out-Null
        } else {
            [Native]::RegisterHotKey($script:Hwnd, $script:HK_SELL, 0, $sellVk) | Out-Null
            [Native]::RegisterHotKey($script:Hwnd, $script:HK_STOP, 0, $stopVk) | Out-Null
        }
    }
}

function Bind-Hotkey([string]$which) {
    $map = @{ Sell = "BtnSellBind"; Stop = "BtnStopBind"; Show = "BtnShowBind" }
    $labelMap = @{ Sell = "BtnSellKey"; Stop = "BtnStopKey"; Show = "BtnShowKey" }
    $btn = $script:MainWindow.FindName($map[$which])
    $orig = $btn.Content; $btn.Content = "请按键..."; $btn.IsEnabled = $false
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([action] {}, [System.Windows.Threading.DispatcherPriority]::Render)
    $vk = Wait-ForKeyPress 5000
    $btn.Content = $orig; $btn.IsEnabled = $true
    if ($vk -ne 0) {
        $name = Get-KeyNameFromVk $vk
        $script:Config.Hotkeys.$which = @{ Vk = $vk; Name = $name }
        $script:MainWindow.FindName($labelMap[$which]).Content = $name
        Register-AllHotkeys
        Save-Config
    }
}

$script:MainWindow.FindName("BtnSellBind").Add_Click({ Bind-Hotkey "Sell" })
$script:MainWindow.FindName("BtnStopBind").Add_Click({ Bind-Hotkey "Stop" })
$script:MainWindow.FindName("BtnShowBind").Add_Click({ Bind-Hotkey "Show" })

$script:MainWindow.FindName("BtnSave").Add_Click({ Read-UI; Show-Toast "配置已保存" })

$script:MainWindow.FindName("BtnStart").Add_Click({
    if ($script:State -eq "Running") { Stop-SellSequence; return }
    Read-UI
    $missing = @()
    foreach ($d in $script:StepDefs) {
        if ($d.Type -eq "click" -and -not $script:Config.Points.ContainsKey($d.Id)) {
            $missing += $d.Label
        }
    }
    if ($missing.Count -gt 0) { Show-Toast "请先配置坐标"; return }
    $script:MainWindow.Hide()
    Show-StatusWindow
})

$script:MainWindow.FindName("BtnPickup").Add_Click({ Show-ModeSelector })

$script:StatusWindow.FindName("BtnCfg").Add_Click({
    $script:StatusWindow.Hide()
    $script:MainWindow.Show()
    $script:MainWindow.Activate()
})
$script:StatusWindow.FindName("BtnMin").Add_Click({
    $script:StatusWindow.Hide()
    if ($script:Config.Settings.ShowHintOnHide) {
        Show-Toast "已收起 · 按 $($script:Config.Hotkeys.Show.Name) 唤出"
    }
})
$script:StatusWindow.Add_MouseRightButtonUp({
    $menu = New-Object System.Windows.Controls.ContextMenu
    $m1 = New-Object System.Windows.Controls.MenuItem; $m1.Header = "打开配置"
    $m1.Add_Click({ $script:StatusWindow.Hide(); $script:MainWindow.Show(); $script:MainWindow.Activate() })
    $menu.Items.Add($m1) | Out-Null
    $m2 = New-Object System.Windows.Controls.MenuItem; $m2.Header = "收起窗口"
    $m2.Add_Click({ $script:StatusWindow.Hide(); if ($script:Config.Settings.ShowHintOnHide) { Show-Toast "已收起 · 按 $($script:Config.Hotkeys.Show.Name) 唤出" } })
    $menu.Items.Add($m2) | Out-Null
    $menu.IsOpen = $true
})
#endregion

#region ---------- 13. 托盘 ----------
function New-LinTrayIconData {
    $size = 32
    $bmp = [System.Drawing.Bitmap]::new($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)
    $fillBrush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(255, 79, 142, 247))
    $points = [System.Drawing.Point[]]@(
        [System.Drawing.Point]::new(16, 2),
        [System.Drawing.Point]::new(30, 28),
        [System.Drawing.Point]::new(2, 28)
    )
    $g.FillPolygon($fillBrush, $points)
    $fillBrush.Dispose()
    $bgBrush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(255, 15, 17, 21))
    $lightning = [System.Drawing.Point[]]@(
        [System.Drawing.Point]::new(18, 8),
        [System.Drawing.Point]::new(10, 18),
        [System.Drawing.Point]::new(16, 18),
        [System.Drawing.Point]::new(12, 26),
        [System.Drawing.Point]::new(22, 14),
        [System.Drawing.Point]::new(16, 14)
    )
    $g.FillPolygon($bgBrush, $lightning)
    $bgBrush.Dispose()
    $g.Dispose()
    $hIcon = $bmp.GetHicon()
    $icon = [System.Drawing.Icon]::FromHandle($hIcon)
    return @{ Bitmap = $bmp; Icon = $icon; HIcon = $hIcon }
}

$script:TrayIconData = New-LinTrayIconData
$script:NotifyIcon = New-Object System.Windows.Forms.NotifyIcon
$script:NotifyIcon.Icon = $script:TrayIconData.Icon
$script:NotifyIcon.Text = "麟枢 · 三角洲交易行助手"
$script:NotifyIcon.Visible = $true

$script:NotifyIcon.Add_MouseClick({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $script:StatusWindow.Dispatcher.Invoke([Action] { Show-StatusWindow })
    }
})

$contextMenu = New-Object System.Windows.Forms.ContextMenuStrip
$menuItemConfig = New-Object System.Windows.Forms.ToolStripMenuItem("打开配置窗口")
$menuItemConfig.Add_Click({
    $script:MainWindow.Dispatcher.Invoke([Action] {
        $script:StatusWindow.Hide()
        $script:MainWindow.Show(); $script:MainWindow.Activate()
    })
})
$menuItemShowStatus = New-Object System.Windows.Forms.ToolStripMenuItem("显示状态窗")
$menuItemShowStatus.Add_Click({ $script:StatusWindow.Dispatcher.Invoke([Action] { Show-StatusWindow }) })
$menuItemExit = New-Object System.Windows.Forms.ToolStripMenuItem("完全退出")
$menuItemExit.Add_Click({ $script:MainWindow.Dispatcher.Invoke([Action] { [System.Windows.Application]::Current.Shutdown() }) })

$contextMenu.Items.Add($menuItemConfig) | Out-Null
$contextMenu.Items.Add($menuItemShowStatus) | Out-Null
$contextMenu.Items.Add($menuItemExit) | Out-Null
$script:NotifyIcon.ContextMenuStrip = $contextMenu

function Show-StatusWindow {
    $screenW = [System.Windows.SystemParameters]::PrimaryScreenWidth
    $screenH = [System.Windows.SystemParameters]::PrimaryScreenHeight
    switch ($script:Config.Settings.StatusPos) {
        "TopLeft"     { $script:StatusWindow.Left = 40; $script:StatusWindow.Top = 40 }
        "TopRight"    { $script:StatusWindow.Left = $screenW - 176; $script:StatusWindow.Top = 40 }
        "BottomLeft"  { $script:StatusWindow.Left = 40; $script:StatusWindow.Top = $screenH - 240 }
        "BottomRight" { $script:StatusWindow.Left = $screenW - 176; $script:StatusWindow.Top = $screenH - 240 }
        "Center"      { $script:StatusWindow.Left = ($screenW - 136) / 2; $script:StatusWindow.Top = ($screenH - 200) / 2 }
        default       { $script:StatusWindow.Left = $screenW - 176; $script:StatusWindow.Top = 40 }
    }

    $prevFg = [Native]::GetForegroundWindow()
    $script:StatusWindow.Show()
    $script:StatusWindow.Dispatcher.Invoke([Action] {
        $helper = New-Object System.Windows.Interop.WindowInteropHelper($script:StatusWindow)
        $hwnd = $helper.Handle
        if ($hwnd -ne [IntPtr]::Zero) {
            [Native]::SetWindowPos($hwnd, [IntPtr](-1), 0, 0, 0, 0, 0x0001 -bor 0x0002 -bor 0x0010 -bor 0x0040) | Out-Null
        }
        Update-StatusIndicators
        Update-StatusWindowText
    })

    Start-Sleep -Milliseconds 30
    $curFg = [Native]::GetForegroundWindow()
    $helper = New-Object System.Windows.Interop.WindowInteropHelper($script:StatusWindow)
    $statusHwnd = $helper.Handle
    if ($prevFg -ne [IntPtr]::Zero -and $curFg -ne $prevFg -and $curFg -eq $statusHwnd) {
        [Native]::SetForegroundWindow($prevFg) | Out-Null
    }
}
#endregion

#region ---------- 14. 主入口 ----------
$script:MainWindow.Add_SourceInitialized({
    $helper = New-Object System.Windows.Interop.WindowInteropHelper($script:MainWindow)
    $script:Hwnd = [IntPtr]$helper.Handle
    $script:HwndSource = [System.Windows.Interop.HwndSource]::FromHwnd($script:Hwnd)
    $script:HwndSource.AddHook([System.Windows.Interop.HwndSourceHook] {
        param($hwnd, $msg, $wParam, $lParam, [ref]$handled)
        if ($msg -eq 0x0312) {
            $id = $wParam.ToInt32()
            switch ($id) {
                $script:HK_TOGGLE { Invoke-ToggleHotkey }
                $script:HK_SELL   { if ($script:StatusWindow.IsVisible -and $script:State -eq "Idle") { Start-SellSequence } }
                $script:HK_STOP   { Stop-SellSequence }
                $script:HK_SHOW   { Show-StatusWindow }
            }
            $handled.Value = $true
            return
        }
        $handled.Value = $false
    })
    Register-AllHotkeys
})

$script:App = New-Object System.Windows.Application
$script:App.ShutdownMode = "OnMainWindowClose"

$script:App.Add_Exit({
    Unlock-Mouse
    try { if ($script:StepTimer)    { $script:StepTimer.Stop() } }    catch {}
    try { if ($script:PickupTimer)  { $script:PickupTimer.Stop() } }  catch {}
    try { if ($script:HintTimer)    { $script:HintTimer.Stop() } }    catch {}
    try { if ($script:overlayTimer) { $script:overlayTimer.Stop() } } catch {}
    try { Register-AllHotkeys -UnregisterOnly } catch {}
    try { if ($script:NotifyIcon) { $script:NotifyIcon.Visible = $false; $script:NotifyIcon.Dispose() } } catch {}
    try { if ($script:TrayIconData -and $script:TrayIconData.HIcon -ne [IntPtr]::Zero) { [Native]::DestroyIcon($script:TrayIconData.HIcon) | Out-Null } } catch {}
    try { if ($script:AppMutex) { $script:AppMutex.Dispose() } } catch {}
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    [System.Environment]::Exit(0)
})

$script:App.Run($script:MainWindow) | Out-Null
#endregion