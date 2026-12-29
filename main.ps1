#requires -RunAsAdministrator
# ============================================================
#  麟枢 LinPivot · 三角洲交易行上架助手 (v0.4.0)
# ============================================================

#region ---------- 0. 依赖 / DPI 感知 ----------
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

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
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr hWnd, int nIndex);
    [DllImport("user32.dll", EntryPoint="SetWindowLongPtrW")] public static extern IntPtr SetWindowLongPtr(IntPtr hWnd, int nIndex, IntPtr dwNewLong);

    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }

    const uint INPUT_MOUSE = 0, INPUT_KEYBOARD = 1;
    const uint KEYEVENTF_KEYUP = 0x0002;
    const uint MOUSEEVENTF_LEFTDOWN = 0x0002, MOUSEEVENTF_LEFTUP = 0x0004;
    const uint MOUSEEVENTF_MOVE = 0x0001, MOUSEEVENTF_ABSOLUTE = 0x8000, MOUSEEVENTF_VIRTUALDESK = 0x4000;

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

    [DllImport("user32.dll")] public static extern int GetSystemMetrics(int nIndex);
    // 绝对模式 + 归一化坐标：把光标"真实移动"到虚拟屏幕像素 (x, y)，分步调用可产生可见移动轨迹
    public static void MoveMouseAbs(int x, int y) {
        int vx = GetSystemMetrics(76), vy = GetSystemMetrics(77);   // SM_XVIRTUALSCREEN / SM_YVIRTUALSCREEN
        int vw = GetSystemMetrics(78), vh = GetSystemMetrics(79);   // SM_CXVIRTUALSCREEN / SM_CYVIRTUALSCREEN
        int dx = (vw <= 1) ? 0 : (int)(((long)(x - vx) * 65535) / (vw - 1));
        int dy = (vh <= 1) ? 0 : (int)(((long)(y - vy) * 65535) / (vh - 1));
        var a = new INPUT[1]; a[0].type = INPUT_MOUSE;
        a[0].u.mi.dx = dx; a[0].u.mi.dy = dy;
        a[0].u.mi.dwFlags = MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK;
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

# 重复点击（枪支调价减号）的固定间隔：不抖动、不开放配置，改这里即可。
# 每下总节拍 ≈ 本值 + 点击动作自带的 40ms 移动等待 + 20ms 按下保持（定时器 20ms 粒度还有一点自然误差）。
$script:RepeatClickWaitMs = 40
$script:RepeatMin = 0
$script:RepeatMax = 50
$script:RepeatDefault = 5
$script:MaxDelayMs = 10000
$script:ConfigVersion = 2

# 多套方案定义。步骤 Id 在同一方案内唯一；HasDelay 表示该步骤后有可配的延迟范围；
# DelayFloor 为延迟安全下限（低于它会出问题，界面读写和加载配置时都会自动抬高到该值）；NoRange 表示该步骤固定精准坐标、不使用范围模式；Repeat 表示可重复点击并配次数。
$script:SchemeDefs = @(
    @{
        Id = "collectible"; Name = "收藏品"; Color = "#4F8EF7"; ActiveForeground = "#FFFFFF"; Ring = "#E64F8EF7"
        Steps = @(
            @{ Id = "s1"; Type = "key";   VkList = @(0x12, 0x44); VkLabel = "Alt+D";      Label = "右键点击出售";     HasDelay = $true;  DelayFloor = 580; Delay = @{ Min = 580; Max = 580 } }
            @{ Id = "s2"; Type = "click"; Label = "上架按钮";                             Prompt = "在「出售」窗口右下角，找到绿色的【上架】按钮，把鼠标停在按钮正中央"; HasDelay = $true; DelayFloor = 700; Delay = @{ Min = 700; Max = 700 }; Guide = "s2.jpg"; GuideCaption = "出售窗口 → 右下角绿色「上架」按钮" }
            @{ Id = "s3"; Type = "click"; Label = "点击价格输入框";                       Prompt = "在「上架物品」窗口右下角，找到「参考价格」下面显示数字的【价格输入框】，停在输入框正中央"; HasDelay = $true; DelayFloor = 15; Delay = @{ Min = 20; Max = 20 }; Guide = "s3.jpg"; GuideCaption = "参考价格下方的数字输入框" }
            @{ Id = "s4"; Type = "key";   VkList = @(0x08, 0x0D); VkLabel = "退格+回车";  Label = "退一位并确认";   HasDelay = $true;  DelayFloor = 15; Delay = @{ Min = 20; Max = 20 } }
            @{ Id = "s5"; Type = "click"; Label = "价格柱子选择";                         Prompt = "在左侧柱状图里，找到要卖的价格柱子（通常从右往左第二个），停在柱子正中间"; HasDelay = $true; DelayFloor = 15; Delay = @{ Min = 20; Max = 20 }; Guide = "s5.jpg"; GuideCaption = "左侧柱状图 → 要选的价格柱子" }
            @{ Id = "s6"; Type = "click"; Label = "选择最大出售数量";                     Prompt = "在右侧「出售数量」滑块条上，把鼠标停在滑块【最右端】的位置"; HasDelay = $true; DelayFloor = 15; Delay = @{ Min = 20; Max = 20 }; NoRange = $true; Guide = "s6.jpg"; GuideCaption = "出售数量滑块 → 最右端" }
            @{ Id = "s7"; Type = "click"; Label = "最终上架";                             Prompt = "确认价格和数量后，把鼠标停在窗口底部绿色【上架】按钮正中央"; HasDelay = $false; Guide = "s7.jpg"; GuideCaption = "窗口底部绿色「上架」按钮" }
        )
    },
    @{
        Id = "firearm"; Name = "枪支"; Color = "#F5A623"; ActiveForeground = "#14171D"; Ring = "#E6F5A623"
        Steps = @(
            @{ Id = "f1"; Type = "key";   VkList = @(0x12, 0x44); VkLabel = "Alt+D";      Label = "右键点击出售";     HasDelay = $true;  DelayFloor = 580; Delay = @{ Min = 580; Max = 580 } }
            @{ Id = "f2"; Type = "click"; Label = "上架按钮";                             Prompt = "在「出售」窗口右下角，找到绿色的【上架】按钮，把鼠标停在按钮正中央"; HasDelay = $true; DelayFloor = 700; Delay = @{ Min = 700; Max = 700 }; Guide = "s2.jpg"; GuideCaption = "出售窗口 → 右下角绿色「上架」按钮" }
            @{ Id = "f3"; Type = "click"; Label = "点减号（调价）";                       Prompt = "在「上架物品」窗口右下角，找到价格输入框左侧的【− 减号】按钮，停在减号正中央"; HasDelay = $false; Repeat = $true; Guide = "f3.jpg"; GuideCaption = "价格输入框左侧的「− 减号」按钮" }
            @{ Id = "f4"; Type = "click"; Label = "最终上架";                             Prompt = "确认价格和数量后，把鼠标停在窗口底部绿色【上架】按钮正中央"; HasDelay = $false; Guide = "s7.jpg"; GuideCaption = "窗口底部绿色「上架」按钮" }
        )
    }
)
$script:DelayFloorMap = @{}
$script:StepDefMap = @{}
foreach ($sch in $script:SchemeDefs) {
    foreach ($st in $sch.Steps) {
        if ($st.HasDelay) { $script:DelayFloorMap["$($sch.Id)|$($st.Id)"] = [int]$st.DelayFloor }
        $script:StepDefMap["$($sch.Id)|$($st.Id)"] = $st
    }
}

function New-DefaultConfig {
    $cfg = [ordered]@{
        Version = $script:ConfigVersion
        ActiveScheme = $script:SchemeDefs[0].Id
        Hotkeys = [ordered]@{
            Sell = @{ Vk = 0; Mod = 0; Name = "未绑定" }
            Stop = @{ Vk = 0; Mod = 0; Name = "未绑定" }
            Show = @{ Vk = 121; Mod = 0; Name = "F10" }
        }
        Settings = @{ ShowHintOnHide = $true; StatusPos = "TopRight" }
        Schemes = [ordered]@{}
        Screen = @{ W = 0; H = 0 }
    }
    foreach ($sch in $script:SchemeDefs) {
        $sd = [ordered]@{ Delays = [ordered]@{}; Points = [ordered]@{}; Repeats = [ordered]@{} }
        foreach ($st in $sch.Steps) {
            if ($st.HasDelay) { $sd.Delays[$st.Id] = @{ Min = [int]$st.Delay.Min; Max = [int]$st.Delay.Max } }
            if ($st.Repeat)   { $sd.Repeats[$st.Id] = $script:RepeatDefault }
        }
        $cfg.Schemes[$sch.Id] = $sd
    }
    return $cfg
}
$script:Config = New-DefaultConfig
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
$script:BrandBitmap = $null
function Get-BrandBitmap {
    if ($script:BrandBitmap) { return $script:BrandBitmap }
    $path = Join-Path $script:ScriptDir "assets\logo.png"
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try {
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit()
        $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bmp.UriSource = [System.Uri]::new($path)
        $bmp.EndInit()
        $bmp.Freeze()
        $script:BrandBitmap = $bmp
        return $bmp
    } catch { return $null }
}
function Set-WindowBrandImages($win) {
    if (-not $win) { return }
    $bmp = Get-BrandBitmap
    if ($bmp) {
        foreach ($name in @("BrandLogo", "StatusLogo")) {
            $img = $win.FindName($name)
            if ($img) { $img.Source = $bmp }
        }
        if ($win -eq $script:MainWindow) {
            try { $win.Icon = $bmp } catch {}
        }
    }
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
function Get-HotkeyDisplayName([int]$vk, [int]$mod) {
    $parts = @()
    if (($mod -band 0x0002) -ne 0) { $parts += "Ctrl" }
    if (($mod -band 0x0004) -ne 0) { $parts += "Shift" }
    if (($mod -band 0x0001) -ne 0) { $parts += "Alt" }
    $name = Get-KeyNameFromVk $vk
    if ($parts.Count -gt 0) { return (($parts + $name) -join "+") }
    return $name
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
        $mod = 0
        if (([Native]::GetAsyncKeyState(0x11) -band 0x8000) -ne 0) { $mod = $mod -bor 0x0002 }   # Ctrl
        if (([Native]::GetAsyncKeyState(0x10) -band 0x8000) -ne 0) { $mod = $mod -bor 0x0004 }   # Shift
        if (([Native]::GetAsyncKeyState(0x12) -band 0x8000) -ne 0) { $mod = $mod -bor 0x0001 }   # Alt
        for ($vk = 1; $vk -lt 255; $vk++) {
            if ($vk -eq 0x01 -or $vk -eq 0x02 -or $vk -eq 0x04) { continue }   # 鼠标键
            if ($vk -eq 0x10 -or $vk -eq 0x11 -or $vk -eq 0x12) { continue }  # 修饰键不作主键
            if ($vk -eq 0x1B) { continue }                                      # Esc 不可绑
            if (([Native]::GetAsyncKeyState($vk) -band 0x8000) -ne 0) { return @{ Vk = $vk; Mod = $mod } }
        }
        Start-Sleep -Milliseconds 15
    }
    return @{ Vk = 0; Mod = 0 }
}
function Get-SchemeDef([string]$id) {
    foreach ($s in $script:SchemeDefs) { if ($s.Id -eq $id) { return $s } }
    return $script:SchemeDefs[0]
}
#endregion

#region ---------- 5. 配置读写 ----------
function Load-Config {
    $script:NeedWriteDefaultConfig = $false
    if (-not (Test-Path -LiteralPath $script:ConfigPath)) { $script:NeedWriteDefaultConfig = $true; return }
    try {
        $raw = Get-Content -LiteralPath $script:ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -eq $raw) { $script:NeedWriteDefaultConfig = $true; return }
        # 旧版配置不迁移：不是 v2 结构就按默认空配置启动
        if ($null -eq $raw.Version -or [int]$raw.Version -lt $script:ConfigVersion) { $script:NeedWriteDefaultConfig = $true; return }

        if ($raw.ActiveScheme) {
            $sid = [string]$raw.ActiveScheme
            foreach ($sch in $script:SchemeDefs) {
                if ($sch.Id -eq $sid) { $script:Config.ActiveScheme = $sid; break }
            }
        }
        if ($raw.Hotkeys) {
            foreach ($k in @("Sell", "Stop", "Show")) {
                $h = $raw.Hotkeys.$k
                if ($h) {
                    $vk = 0
                    if ([int]::TryParse([string]$h.Vk, [ref]$vk) -and $vk -ge 1 -and $vk -le 254) {
                        $mod = 0
                        [void][int]::TryParse([string]$h.Mod, [ref]$mod)
                        $nm = [string]$h.Name
                        if ([string]::IsNullOrWhiteSpace($nm)) { $nm = Get-HotkeyDisplayName $vk $mod }
                        $script:Config.Hotkeys[$k] = @{ Vk = $vk; Mod = $mod; Name = $nm }
                    }
                }
            }
        }
        if ($raw.Settings) {
            if ($null -ne $raw.Settings.ShowHintOnHide) { $script:Config.Settings.ShowHintOnHide = [bool]$raw.Settings.ShowHintOnHide }
            if ($raw.Settings.StatusPos) { $script:Config.Settings.StatusPos = [string]$raw.Settings.StatusPos }
        }
        if ($null -ne $raw.Schemes) {
            foreach ($sch in $script:SchemeDefs) {
                $rs = $raw.Schemes.($sch.Id)
                if ($null -eq $rs) { continue }
                $sd = $script:Config.Schemes[$sch.Id]

                if ($null -ne $rs.Delays) {
                    foreach ($st in $sch.Steps) {
                        if (-not $st.HasDelay) { continue }
                        $d = $rs.Delays.($st.Id)
                        if ($null -eq $d) { continue }
                        $mn = 0; $mx = 0
                        if ([int]::TryParse([string]$d.Min, [ref]$mn) -and [int]::TryParse([string]$d.Max, [ref]$mx)) {
                            if ($mn -ge 0 -and $mn -le $script:MaxDelayMs -and $mx -ge 0 -and $mx -le $script:MaxDelayMs) {
                                $floor = 0
                                $fk = "$($sch.Id)|$($st.Id)"
                                if ($script:DelayFloorMap.ContainsKey($fk)) { $floor = [int]$script:DelayFloorMap[$fk] }
                                if ($mn -lt $floor) { $mn = $floor }
                                if ($mx -lt $floor) { $mx = $floor }
                                if ($mx -lt $mn) { $mx = $mn }
                                $sd.Delays[$st.Id] = @{ Min = $mn; Max = $mx }
                            }
                        }
                    }
                }
                if ($null -ne $rs.Repeats) {
                    foreach ($st in $sch.Steps) {
                        if (-not $st.Repeat) { continue }
                        $rp = $rs.Repeats.($st.Id)
                        if ($null -eq $rp) { continue }
                        $n = 0
                        if ([int]::TryParse([string]$rp, [ref]$n)) {
                            if ($n -lt $script:RepeatMin) { $n = $script:RepeatMin }
                            if ($n -gt $script:RepeatMax) { $n = $script:RepeatMax }
                            $sd.Repeats[$st.Id] = $n
                        }
                    }
                }
                if ($null -ne $rs.Points) {
                    foreach ($st in $sch.Steps) {
                        if ($st.Type -ne "click") { continue }
                        $p = $rs.Points.($st.Id)
                        if ($null -eq $p) { continue }
                        $x = 0; $y = 0; $rx = 0; $ry = 0; $pw = 0; $ph = 0
                        if ([int]::TryParse([string]$p.X, [ref]$x) -and [int]::TryParse([string]$p.Y, [ref]$y)) {
                            [void][int]::TryParse([string]$p.RangeX, [ref]$rx)
                            [void][int]::TryParse([string]$p.RangeY, [ref]$ry)
                            [void][int]::TryParse([string]$p.ScreenW, [ref]$pw)
                            [void][int]::TryParse([string]$p.ScreenH, [ref]$ph)
                            if ($rx -lt 0) { $rx = 0 }
                            if ($ry -lt 0) { $ry = 0 }
                            if ($st.NoRange) { $rx = 0; $ry = 0 }
                            $sd.Points[$st.Id] = @{ X = $x; Y = $y; RangeX = $rx; RangeY = $ry; ScreenW = $pw; ScreenH = $ph }
                        }
                    }
                }
            }
        }
    } catch {}
}
function Save-Config {
    $out = [ordered]@{
        Version      = $script:ConfigVersion
        ActiveScheme = $script:ActiveSchemeId
        Hotkeys      = [ordered]@{
            Sell = [ordered]@{ Name = $script:Config.Hotkeys.Sell.Name; Vk = $script:Config.Hotkeys.Sell.Vk; Mod = [int]$script:Config.Hotkeys.Sell.Mod }
            Stop = [ordered]@{ Name = $script:Config.Hotkeys.Stop.Name; Vk = $script:Config.Hotkeys.Stop.Vk; Mod = [int]$script:Config.Hotkeys.Stop.Mod }
            Show = [ordered]@{ Name = $script:Config.Hotkeys.Show.Name; Vk = $script:Config.Hotkeys.Show.Vk; Mod = [int]$script:Config.Hotkeys.Show.Mod }
        }
        Settings     = [ordered]@{
            ShowHintOnHide = $script:Config.Settings.ShowHintOnHide
            StatusPos      = $script:Config.Settings.StatusPos
        }
        Schemes      = [ordered]@{}
        Screen       = [ordered]@{ W = $script:Config.Screen.W; H = $script:Config.Screen.H }
    }
    foreach ($sch in $script:SchemeDefs) {
        $sd = [ordered]@{ Delays = [ordered]@{}; Points = [ordered]@{}; Repeats = [ordered]@{} }
        $cur = $script:Config.Schemes[$sch.Id]
        foreach ($st in $sch.Steps) {
            if ($st.HasDelay) {
                $d = $cur.Delays[$st.Id]
                $sd.Delays[$st.Id] = [ordered]@{ Min = [int]$d.Min; Max = [int]$d.Max }
            }
            if ($st.Repeat) {
                $sd.Repeats[$st.Id] = [int]$cur.Repeats[$st.Id]
            }
            if ($st.Type -eq "click") {
                $p = $cur.Points[$st.Id]
                if ($p) {
                    $sd.Points[$st.Id] = [ordered]@{
                        X = [int]$p.X; Y = [int]$p.Y; RangeX = [int]$p.RangeX; RangeY = [int]$p.RangeY
                        ScreenW = [int]$p.ScreenW; ScreenH = [int]$p.ScreenH
                    }
                }
            }
        }
        $out.Schemes[$sch.Id] = $sd
    }
    $json = $out | ConvertTo-Json -Depth 12
    try {
        $enc = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($script:ConfigPath, $json, $enc)
    } catch {}
}

Load-Config
$script:ActiveSchemeId = [string]$script:Config.ActiveScheme
$activeOk = $false
foreach ($sch in $script:SchemeDefs) { if ($sch.Id -eq $script:ActiveSchemeId) { $activeOk = $true; break } }
if (-not $activeOk) { $script:ActiveSchemeId = $script:SchemeDefs[0].Id; $script:Config.ActiveScheme = $script:ActiveSchemeId }
$script:EditingScheme = $script:ActiveSchemeId

$script:Config.Screen.W = [int][System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Width
$script:Config.Screen.H = [int][System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Height
if ($script:NeedWriteDefaultConfig) { Save-Config }
#endregion

#region ---------- 6. 鼠标锁 ----------
function Lock-MouseAt([int]$x, [int]$y) {
    [Native]::ClipCursorToRect($x - 1, $y - 1, $x + 1, $y + 1) | Out-Null
}
function Unlock-Mouse {
    [Native]::ClipCursorRelease()
}

# —— 已按下键表与输入包装（A2 按下/抬起兜底）——
$script:HeldKeys = New-Object 'System.Collections.Generic.HashSet[int]'
function Send-KeyDown([int]$vk) { [Native]::KeyDown([uint16]$vk); [void]$script:HeldKeys.Add($vk) }
function Send-KeyUp([int]$vk)   { [Native]::KeyUp([uint16]$vk);   [void]$script:HeldKeys.Remove($vk) }
function Send-MouseDown { [Native]::MouseDown(); [void]$script:HeldKeys.Add(0x01) }
function Send-MouseUp   { [Native]::MouseUp();   [void]$script:HeldKeys.Remove(0x01) }
function Release-AllHeldInput {
    if (-not $script:HeldKeys) { return }
    $held = @($script:HeldKeys)
    $script:HeldKeys.Clear()
    foreach ($vk in $held) {
        if ($vk -eq 0x01) { [Native]::MouseUp() } else { [Native]::KeyUp([uint16]$vk) }
    }
}
#endregion

#region ---------- 7. 状态机 ----------
$script:State           = "Idle"
$script:StepIndex       = 0
$script:RepeatDone      = 0
$script:ActiveSteps     = @()
$script:StepTimer       = $null
$script:LastStepTime    = 0
$script:Clock           = [System.Diagnostics.Stopwatch]::StartNew()   # 高精度计时（QPC），替代 TickCount 消除提前触发抖动
$script:LastHotkeyTime  = 0
$script:WindowHotkeyHintShown = $false
$script:StatusWindow    = $null
$script:MainWindow      = $null
$script:HintWindow      = $null
$script:HintTimer       = $null
$script:TargetHwnd      = [IntPtr]::Zero
$script:FocusWarned     = $false
$script:RunStartTime    = $null
$script:SoldCount       = 0
$script:LastRoundTimeStr = "0"
$script:RoundStartCursorX = -1
$script:RoundStartCursorY = -1
$script:UiDirty = $false
$script:SuppressDirty = $false
$script:AllowClose = $false
$script:UnsavedDialogOpen = $false
$script:UnsavedDialogPending = $false
$script:UnsavedDialogWindow = $null
$script:UnsavedChoice = "cancel"
$script:ReadUiAdjusted = $false
$script:ReadUiAdjustMsg = ""

function Update-DirtyIndicator {
    if (-not $script:MainWindow) { return }
    $btn = $script:MainWindow.FindName("BtnSave")
    $hint = $script:MainWindow.FindName("TxtDirtyHint")
    if (-not $btn) { return }
    if ($script:UiDirty) {
        $btn.Content = "保存配置 •"
        $btn.ToolTip = "有未保存的修改"
        if ($hint) { $hint.Visibility = "Visible" }
    } else {
        $btn.Content = "保存配置"
        $btn.ToolTip = $null
        if ($hint) { $hint.Visibility = "Collapsed" }
    }
}
function Set-UiDirty([bool]$dirty) {
    $script:UiDirty = $dirty
    Update-DirtyIndicator
}

function Update-StatusIndicators {
    if ($script:StatusWindow) {
        $dot = $script:StatusWindow.FindName("StatusDot")
        if ($dot) {
            $color = switch ($script:State) {
                "Running" { "#4CAF50" }
                "Stopped" { "#E57373" }
                default   { "#5E687D" }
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
            $st = $script:StatusWindow.FindName("TxtState")
            if ($st) {
                if ($script:State -eq "Running") { $st.Text = "运行中"; $st.Foreground = New-Brush "#4CAF50" }
                else { $st.Text = "待命"; $st.Foreground = New-Brush "#9AA3B5" }
            }
        }
    }
    Update-StartButton
}

function Update-StartButton {
    $btn = $script:MainWindow.FindName("BtnStart")
    if (-not $btn) { return }
    $breath = $script:MainWindow.FindName("BreathDot")
    # 主界面在运行时本来就会隐藏，所以按钮始终固定为“启动售卖”，不做文案/样式切换
    $btn.Content = "启动售卖"
    $btn.Style = $script:MainWindow.FindResource("PrimaryButton")
    if ($breath) {
        $breath.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
        $breath.Visibility = "Collapsed"
    }
    $missing = 0
    $scheme = Get-SchemeDef $script:ActiveSchemeId
    $sd = $script:Config.Schemes[$scheme.Id]
    if ($sd) {
        foreach ($d in $scheme.Steps) {
            if ($d.Type -eq "click" -and -not $sd.Points.Contains($d.Id)) { $missing++ }
        }
    }
    if ($missing -gt 0) {
        $btn.IsEnabled = $false
        $btn.Opacity = 0.42
        $btn.ToolTip = "请先配置当前方案的全部坐标"
    } else {
        $btn.IsEnabled = $true
        $btn.Opacity = 1.0
        $btn.ToolTip = "打开悬浮小窗；小窗显示时，售卖热键才会生效"
    }
}

function Invoke-SellStep([int]$idx, [bool]$Quick = $false) {
    $def = $script:ActiveSteps[$idx]
    try {
        if ($def.Type -eq "key") {
            $keys = $def.VkList
            if ($keys.Count -eq 2 -and $keys[0] -eq 0x12) {
                Send-KeyDown ([int]$keys[0]); Start-Sleep -Milliseconds 50
                Send-KeyDown ([int]$keys[1]); Start-Sleep -Milliseconds 60
                Send-KeyUp   ([int]$keys[1]); Start-Sleep -Milliseconds 20
                Send-KeyUp   ([int]$keys[0])
            } else {
                foreach ($vk in $keys) {
                    Send-KeyDown ([int]$vk); Start-Sleep -Milliseconds 20
                    Send-KeyUp   ([int]$vk); Start-Sleep -Milliseconds 30
                }
            }
        }
        elseif ($def.Type -eq "click") {
            if ($Quick) {
                # 连点后续：同一位置直接点，不移动、不解锁、不等 40ms
                Send-MouseDown; Start-Sleep -Milliseconds 30; Send-MouseUp
            } else {
                $p = $script:Config.Schemes[$script:ActiveSchemeId].Points[$def.Id]
                if (-not $p) { return }
                $rx = if ($p.RangeX -gt 0 -and -not $def.NoRange) { $p.RangeX } else { 0 }
                $ry = if ($p.RangeY -gt 0 -and -not $def.NoRange) { $p.RangeY } else { 0 }
                $x = $p.X + $(if ($rx -gt 0) { $script:rng.Next(-$rx, $rx + 1) } else { 0 })
                $y = $p.Y + $(if ($ry -gt 0) { $script:rng.Next(-$ry, $ry + 1) } else { 0 })

                Unlock-Mouse
                # 分 4 步真实移动进目标中心（预热游戏 hover 状态，避免 teleport 落空）→ 锁 → 停 40ms → 单击
                $pt0 = New-Object Native+POINT
                [Native]::GetCursorPos([ref]$pt0) | Out-Null
                $steps = 4
                for ($i = 1; $i -le $steps; $i++) {
                    $mx = [int][math]::Round($pt0.X + ($x - $pt0.X) * $i / $steps)
                    $my = [int][math]::Round($pt0.Y + ($y - $pt0.Y) * $i / $steps)
                    [Native]::MoveMouseAbs($mx, $my)
                    Start-Sleep -Milliseconds 8
                }
                Lock-MouseAt $x $y
                Start-Sleep -Milliseconds 40
                Send-MouseDown; Start-Sleep -Milliseconds 30; Send-MouseUp
            }
        }
    } finally {
        Release-AllHeldInput
    }
}

function Start-SellSequence {
    if ($script:State -eq "Running") { return }
    $scheme = Get-SchemeDef $script:ActiveSchemeId
    $steps = @($scheme.Steps)
    $missing = 0
    foreach ($d in $steps) {
        if ($d.Type -eq "click" -and -not $script:Config.Schemes[$scheme.Id].Points.Contains($d.Id)) { $missing++ }
    }
    if ($missing -gt 0) { Show-Toast "【$($scheme.Name)】还有 $missing 个坐标未配置"; return }

    # 起手前一次性校验分辨率（每个点记录了拾取时的屏幕分辨率）
    try {
        $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
        $curW = [int]$b.Width; $curH = [int]$b.Height
        foreach ($d in $steps) {
            if ($d.Type -ne "click") { continue }
            $p = $script:Config.Schemes[$scheme.Id].Points[$d.Id]
            if ($p -and [int]$p.ScreenW -gt 0 -and [int]$p.ScreenH -gt 0) {
                if ([int]$p.ScreenW -ne $curW -or [int]$p.ScreenH -ne $curH) {
                    Show-Toast "分辨率已变化，请重新拾取坐标" -DurationMs 2200
                    return
                }
            }
        }
    } catch {}

    $script:ActiveSteps = $steps
    $script:TargetHwnd = [Native]::GetForegroundWindow()
    $script:FocusWarned = $false
    $script:StepIndex = 0
    $script:RepeatDone = 0
    $script:State = "Running"
    Register-AllHotkeys                 # Running 时注册 ESC 急停，并保证停止热键常驻
    $script:LastStepTime = $script:Clock.Elapsed.TotalMilliseconds
    $script:RunStartTime = [DateTime]::Now

    # 起手立即锁死人类鼠标，并记住本轮开始时的鼠标位置（本轮结束或被打断时归还）
    $pt = New-Object Native+POINT
    [Native]::GetCursorPos([ref]$pt) | Out-Null
    $script:RoundStartCursorX = [int]$pt.X
    $script:RoundStartCursorY = [int]$pt.Y
    Lock-MouseAt $pt.X $pt.Y

    Update-StatusIndicators
    $script:StepTimer.Start()
}

function Stop-SellSequence([bool]$success = $false) {
    # 最后一步「上架」抬起后留 20ms 让游戏消费这次点击，再解锁并把鼠标归位
    if ($success) { Start-Sleep -Milliseconds 20 }
    $restoreX = $script:RoundStartCursorX
    $restoreY = $script:RoundStartCursorY
    $script:RoundStartCursorX = -1
    $script:RoundStartCursorY = -1

    Release-AllHeldInput               # 无论何种结束路径，先把已按下的键/鼠标统一抬起
    Unlock-Mouse
    # 无论正常卖完一轮还是中途被打断，都把鼠标放回按下“开始售卖”时的位置
    if ($restoreX -ge 0 -and $restoreY -ge 0) {
        try { [Native]::SetCursorPos($restoreX, $restoreY) | Out-Null } catch {}
    }

    if ($success) {
        $script:SoldCount++
        if ($script:RunStartTime) {
            $el = [DateTime]::Now - $script:RunStartTime
            $script:LastRoundTimeStr = [string][math]::Floor($el.TotalMilliseconds)
        }
    } else {
        $script:LastRoundTimeStr = "0"
    }
    # 中途打断不保留进度：一律回到 Idle + 第 0 步，下次按售卖从头开始
    $script:State = "Idle"
    Register-AllHotkeys                # 离开 Running：注销 ESC 急停，恢复小窗显隐门控
    $script:StepIndex = 0
    $script:RepeatDone = 0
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
    if ($c) { $c.Text = [string]$script:SoldCount }
}

function On-StepTimerTick {
    try {
        if ($script:State -ne "Running") { return }
        $now = $script:Clock.Elapsed.TotalMilliseconds
        $wait = 0
        $totalSteps = $script:ActiveSteps.Count
        if ($totalSteps -le 0) { Stop-SellSequence; return }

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
        } else {
            $curDef = $script:ActiveSteps[$script:StepIndex]
            if ($curDef -and $curDef.Repeat -and $script:RepeatDone -gt 0) {
                # 重复点击中途：固定间隔，不抖动
                $wait = $script:RepeatClickWaitMs
            } else {
                $prevDef = $script:ActiveSteps[$script:StepIndex - 1]
                if ($prevDef) {
                    if ($prevDef.Repeat) {
                        $wait = $script:RepeatClickWaitMs
                    } elseif ($prevDef.HasDelay) {
                        $d = $script:Config.Schemes[$script:ActiveSchemeId].Delays[$prevDef.Id]
                        if ($d) { $wait = Get-RandomDelay ([int]$d.Min) ([int]$d.Max) }
                    }
                }
            }
        }
        if (($now - $script:LastStepTime) -lt $wait) { return }

        $def = $script:ActiveSteps[$script:StepIndex]

        if ($def.Repeat) {
            $count = [int]$script:Config.Schemes[$script:ActiveSchemeId].Repeats[$def.Id]
            if ($count -lt $script:RepeatMin) { $count = $script:RepeatMin }
            if ($count -gt $script:RepeatMax) { $count = $script:RepeatMax }
            if ($count -le 0) {
                # 次数为 0：跳过本步骤
                $script:RepeatDone = 0
                $script:StepIndex++
                $script:LastStepTime = $script:Clock.Elapsed.TotalMilliseconds
                if ($script:StepIndex -ge $totalSteps) { Stop-SellSequence -success $true }
                return
            }
            Invoke-SellStep $script:StepIndex ($script:RepeatDone -gt 0)
            $script:LastStepTime = $script:Clock.Elapsed.TotalMilliseconds
            $script:RepeatDone++
            if ($script:RepeatDone -ge $count) {
                $script:RepeatDone = 0
                $script:StepIndex++
                if ($script:StepIndex -ge $totalSteps) { Stop-SellSequence -success $true }
            }
            return
        }

        Invoke-SellStep $script:StepIndex
        $script:LastStepTime = $script:Clock.Elapsed.TotalMilliseconds
        $script:StepIndex++
        if ($script:StepIndex -ge $totalSteps) { Stop-SellSequence -success $true }
    } catch {
        Stop-SellSequence
    }
}
#endregion

#region ---------- 8. UI XAML ----------
$xamlMain = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="麟枢 · 三角洲交易行上架助手" Width="860" Height="700"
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
            <Setter Property="Background" Value="#1F9D63"/>
            <Setter Property="Height" Value="40"/>
            <Setter Property="MinWidth" Value="160"/>
            <Setter Property="Padding" Value="24,0"/>
            <Setter Property="FontSize" Value="14.5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="#1F9D63" CornerRadius="8"
                                BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#25B273"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#178350"/>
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
            <Setter Property="Foreground" Value="#D2DAE8"/>
            <Setter Property="Background" Value="#192130"/>
            <Setter Property="Height" Value="40"/>
            <Setter Property="MinWidth" Value="130"/>
            <Setter Property="Padding" Value="20,0"/>
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="8"
                                BorderBrush="#2E394C" BorderThickness="1"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#232D3F"/>
                                <Setter TargetName="bd" Property="BorderBrush" Value="#42526B"/>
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
            <Setter Property="Foreground" Value="#98A6BD"/>
            <Setter Property="Background" Value="#212A3A"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="Padding" Value="8,3"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="5"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#303D54"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="KbdButton" TargetType="Button">
            <Setter Property="Foreground" Value="#E4E7EC"/>
            <Setter Property="Background" Value="#263248"/>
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
            <Setter Property="Background" Value="#192131"/>
            <Setter Property="Foreground" Value="#DCE5F3"/>
            <Setter Property="BorderBrush" Value="#303C50"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="4,4"/>
            <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="HorizontalContentAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="5"
                                BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
                            <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="BorderBrush" Value="#42516A"/>
                            </Trigger>
                            <Trigger Property="IsFocused" Value="True">
                                <Setter TargetName="bd" Property="BorderBrush" Value="#4F8EF7"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="TabRadio" TargetType="RadioButton">
            <Setter Property="Foreground" Value="#8D99AE"/>
            <Setter Property="FontSize" Value="13.5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="17,7"/>
            <Setter Property="Margin" Value="0,0,6,0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="RadioButton">
                        <Border x:Name="bd" Background="Transparent" BorderThickness="1"
                                BorderBrush="Transparent" CornerRadius="7" Padding="{TemplateBinding Padding}">
                            <ContentPresenter ContentSource="Content" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#21304A"/>
                                <Setter TargetName="bd" Property="BorderBrush" Value="#34558A"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter Property="Foreground" Value="#D9E2F0"/>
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
                        <Border x:Name="bd" Background="#1C2534" CornerRadius="6"
                                BorderBrush="#344258" BorderThickness="1">
                            <Grid>
                                <Rectangle x:Name="dot" Width="8" Height="8" Fill="#64728A"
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
            <Setter Property="Foreground" Value="#AEB9CC"/>
            <Setter Property="FontSize" Value="13.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Border x:Name="box" Width="16" Height="16" CornerRadius="3"
                                    Background="#1C2534" BorderBrush="#3A4860" BorderThickness="1"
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

    <Border BorderBrush="#262E3E" BorderThickness="1">
        <Border.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                <GradientStop Color="#11161F" Offset="0"/>
                <GradientStop Color="#0C1016" Offset="1"/>
            </LinearGradientBrush>
        </Border.Background>
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <Grid x:Name="HeaderBar" Grid.Row="0" Margin="24,18,24,0" Background="Transparent">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                    <Image x:Name="BrandLogo" Width="42" Height="42" Stretch="Uniform"
                           RenderOptions.BitmapScalingMode="HighQuality" VerticalAlignment="Center"/>
                    <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock Text="麟枢" FontSize="22" FontWeight="SemiBold" Foreground="#F3F7FD" VerticalAlignment="Center"/>
                            <TextBlock Text="LinPivot" FontSize="11" Foreground="#7F91AC" VerticalAlignment="Bottom"
                                       FontFamily="Cascadia Mono, Consolas" Margin="8,0,0,4"/>
                        </StackPanel>
                        <TextBlock Text="三角洲交易行上架助手" FontSize="12" Foreground="#7E8A9E" Margin="0,3,0,0"/>
                    </StackPanel>
                </StackPanel>

                <Button Grid.Column="1" x:Name="BtnCloseMain" Style="{StaticResource CloseButton}"
                        VerticalAlignment="Center" ToolTip="退出程序" Margin="0,0,4,0"/>
            </Grid>

            <Border Grid.Row="1" Margin="24,14,24,0" BorderBrush="#222A37" BorderThickness="0,0,0,1">
                <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
                    <StackPanel x:Name="SchemeTabs" Orientation="Horizontal"/>
                    <Border Width="1" Height="16" Background="#2B3648" Margin="6,0,8,0" VerticalAlignment="Center"/>
                    <RadioButton x:Name="TabSettings" GroupName="MainTab"
                                 Style="{StaticResource TabRadio}" VerticalAlignment="Center"
                                 ToolTip="按键、小窗位置与关于">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock Text="&#xE713;" FontFamily="Segoe MDL2 Assets" FontSize="12.5"
                                       VerticalAlignment="Center" Margin="0,0,6,0"/>
                            <TextBlock Text="设置" VerticalAlignment="Center"/>
                        </StackPanel>
                    </RadioButton>
                </StackPanel>
            </Border>

            <Grid Grid.Row="2" Margin="24,20,32,14">

                <Grid x:Name="PanelFlow">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>

                    <Grid Grid.Row="0" Margin="0,0,0,12">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Border x:Name="FlowAccentBar" Width="4" Height="16" Background="#4F8EF7" CornerRadius="2"
                                    VerticalAlignment="Center" Margin="0,0,10,0"/>
                            <TextBlock x:Name="TxtSchemeTitle" Text="操作流程" FontSize="15" FontWeight="SemiBold"
                                       Foreground="#EDF2F9" VerticalAlignment="Center"/>
                        </StackPanel>
                        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
                            <Border Background="#151B25" BorderBrush="#263041" BorderThickness="1" CornerRadius="6"
                                    Padding="9,5" Margin="0,0,10,0" VerticalAlignment="Center">
                                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                    <Path Data="M1,2 H11 V8 H1 Z M4,10 H8" Stroke="#7F8A9E" StrokeThickness="1.2"
                                          StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"
                                          Width="13" Height="12" Stretch="None" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                    <TextBlock x:Name="TxtScreen" FontSize="12" Foreground="#8F9BB0"
                                               FontFamily="Cascadia Mono, Consolas" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Border>
                            <Button x:Name="BtnPickup" Content="重新配置坐标"
                                    Style="{StaticResource SecondaryButtonSmall}"
                                    ToolTip="重新拾取当前方案的全部点击坐标"/>
                        </StackPanel>
                    </Grid>

                    <Border x:Name="RangeDelayTip" Grid.Row="1" Visibility="Collapsed" Background="#241F14"
                            BorderBrush="#5C4A22" BorderThickness="1" CornerRadius="8" Padding="13,9" Margin="0,0,0,10">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <Border Width="22" Height="22" CornerRadius="11" Background="#483916" VerticalAlignment="Center">
                                <TextBlock Text="!" FontSize="13" FontWeight="Bold" Foreground="#F5C06B"
                                           HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Border>
                            <TextBlock Grid.Column="1" Margin="10,0,12,0" VerticalAlignment="Center"
                                       Foreground="#E7D3A5" FontSize="12.5" TextWrapping="Wrap"
                                       Text="范围模式已配置完成：延迟是当前步骤执行后的等待时间，可在下方「延迟范围」列适当调大，更稳更安全。"/>
                            <Button x:Name="BtnDismissRangeTip" Grid.Column="2" Content="知道了" VerticalAlignment="Center"
                                    Background="Transparent" Foreground="#E3C98F" BorderBrush="#6B5628" BorderThickness="1"
                                    Padding="10,4" FontSize="12" Cursor="Hand">
                                <Button.Template>
                                    <ControlTemplate TargetType="Button">
                                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="5"
                                                BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}"
                                                Padding="{TemplateBinding Padding}">
                                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                        </Border>
                                        <ControlTemplate.Triggers>
                                            <Trigger Property="IsMouseOver" Value="True">
                                                <Setter TargetName="bd" Property="Background" Value="#3A2F1B"/>
                                                <Setter Property="Foreground" Value="#FFE2A8"/>
                                            </Trigger>
                                        </ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </Button.Template>
                            </Button>
                        </Grid>
                    </Border>

                    <Border x:Name="TableBorder" Grid.Row="2" Background="#151B24" CornerRadius="10"
                            BorderBrush="#283142" BorderThickness="1">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="40"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>

                            <Border Grid.Row="0" Background="#10161F" CornerRadius="10,10,0,0"
                                    BorderBrush="#222B39" BorderThickness="0,0,0,1">
                                <Grid Margin="18,0,18,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="130"/>
                                        <ColumnDefinition Width="55"/>
                                        <ColumnDefinition Width="55"/>
                                        <ColumnDefinition Width="150"/>
                                        <ColumnDefinition Width="60"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="步骤名" FontSize="12.5" Foreground="#8490A5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBlock Grid.Column="1" Text="坐标" FontSize="12.5" Foreground="#8490A5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBlock Grid.Column="2" Text="X 范围" FontSize="12.5" Foreground="#8490A5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBlock Grid.Column="3" Text="Y 范围" FontSize="12.5" Foreground="#8490A5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBlock Grid.Column="4" Text="延迟范围 (ms)" FontSize="12.5" Foreground="#8490A5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBlock Grid.Column="5" Text="次数" FontSize="12.5" Foreground="#8490A5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                </Grid>
                            </Border>

                            <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                                <StackPanel x:Name="PointList"/>
                            </ScrollViewer>
                        </Grid>
                    </Border>

                    <Border x:Name="EmptyStateCard" Grid.Row="2" Background="#141A24" CornerRadius="10"
                            BorderBrush="#283244" BorderThickness="1" Padding="28,24" Visibility="Collapsed">
                        <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center" MaxWidth="560">
                            <Border Background="#1B2C46" CornerRadius="10" Padding="10,4" HorizontalAlignment="Center">
                                <TextBlock Text="首次使用" FontSize="12" Foreground="#8CB8FF" FontWeight="SemiBold"/>
                            </Border>
                            <TextBlock x:Name="TxtEmptyTitle" Text="先把「收藏品」的坐标配好" FontSize="22" FontWeight="Bold"
                                       Foreground="#FFFFFF" HorizontalAlignment="Center" Margin="0,12,0,0"/>
                            <TextBlock x:Name="TxtEmptySub" Text="当前还差 5 个点击坐标（共 5 个），配齐后自动生成完整步骤表。"
                                       FontSize="13" Foreground="#8F9BB0" TextWrapping="Wrap" TextAlignment="Center" Margin="0,7,0,16"/>

                            <Button x:Name="BtnEmptyPickup" Content="开始配置坐标" HorizontalAlignment="Center" Width="232" Height="42"
                                    Background="#3A7AF0" Foreground="#FFFFFF" BorderThickness="0"
                                    FontSize="14" FontWeight="SemiBold" Cursor="Hand">
                                <Button.Template>
                                    <ControlTemplate TargetType="Button">
                                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="8">
                                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                        </Border>
                                        <ControlTemplate.Triggers>
                                            <Trigger Property="IsMouseOver" Value="True">
                                                <Setter TargetName="bd" Property="Background" Value="#4A87F5"/>
                                            </Trigger>
                                            <Trigger Property="IsPressed" Value="True">
                                                <Setter TargetName="bd" Property="Background" Value="#326CD9"/>
                                            </Trigger>
                                        </ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </Button.Template>
                            </Button>

                            <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,20,0,0">
                                <Border Width="20" Height="20" CornerRadius="10" Background="#24364F" VerticalAlignment="Center">
                                    <TextBlock Text="1" FontSize="11" FontWeight="Bold" Foreground="#BFD9FF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Border>
                                <TextBlock Text="配置坐标" FontSize="12.5" Foreground="#AEB9CC" Margin="7,0,0,0" VerticalAlignment="Center"/>
                                <TextBlock Text="›" FontSize="14" Foreground="#4E5B70" Margin="11,0,11,0" VerticalAlignment="Center"/>
                                <Border Width="20" Height="20" CornerRadius="10" Background="#223248" VerticalAlignment="Center">
                                    <TextBlock Text="2" FontSize="11" FontWeight="Bold" Foreground="#9FB7D8" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Border>
                                <TextBlock Text="启动售卖" FontSize="12.5" Foreground="#AEB9CC" Margin="7,0,0,0" VerticalAlignment="Center"/>
                                <TextBlock Text="›" FontSize="14" Foreground="#4E5B70" Margin="11,0,11,0" VerticalAlignment="Center"/>
                                <Border Width="20" Height="20" CornerRadius="10" Background="#223248" VerticalAlignment="Center">
                                    <TextBlock Text="3" FontSize="11" FontWeight="Bold" Foreground="#9FB7D8" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Border>
                                <TextBlock Text="游戏内按热键" FontSize="12.5" Foreground="#AEB9CC" Margin="7,0,0,0" VerticalAlignment="Center"/>
                            </StackPanel>
                        </StackPanel>
                    </Border>
                </Grid>

                <Grid x:Name="PanelSettings" Visibility="Collapsed">
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel Margin="0,0,4,0">
                            <Grid Margin="0,0,0,10">
                                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                    <Border Width="4" Height="16" Background="#4F8EF7" CornerRadius="2"
                                            VerticalAlignment="Center" Margin="0,0,10,0"/>
                                    <TextBlock Text="按键绑定" FontSize="15" FontWeight="SemiBold"
                                               Foreground="#EDF2F9" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Grid>

                            <Border Background="#151B24" CornerRadius="8" BorderBrush="#283142" BorderThickness="1" Padding="16,2">
                                <StackPanel>
                                    <Grid Height="44">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Grid.Column="0" Text="售卖 / 执行" FontSize="14"
                                                   Foreground="#D6DEEB" VerticalAlignment="Center"/>
                                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                            <Button x:Name="BtnSellKey" Style="{StaticResource KbdButton}" Height="30"/>
                                            <Button x:Name="BtnSellBind" Content="重新绑定"
                                                    Style="{StaticResource SecondaryButtonSmall}" Height="30" Margin="10,0,0,0"/>
                                        </StackPanel>
                                    </Grid>
                                    <Border Height="1" Background="#222B39"/>
                                    <Grid Height="44">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Grid.Column="0" Text="紧急停止" FontSize="14"
                                                   Foreground="#D6DEEB" VerticalAlignment="Center"/>
                                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                            <Button x:Name="BtnStopKey" Style="{StaticResource KbdButton}" Height="30"/>
                                            <Button x:Name="BtnStopBind" Content="重新绑定"
                                                    Style="{StaticResource SecondaryButtonSmall}" Height="30" Margin="10,0,0,0"/>
                                        </StackPanel>
                                    </Grid>
                                    <Border Height="1" Background="#222B39"/>
                                    <Grid Height="44">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Grid.Column="0" Text="唤起小窗" FontSize="14"
                                                   Foreground="#D6DEEB" VerticalAlignment="Center"/>
                                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                            <Button x:Name="BtnShowKey" Style="{StaticResource KbdButton}" Height="30"/>
                                            <Button x:Name="BtnShowBind" Content="重新绑定"
                                                    Style="{StaticResource SecondaryButtonSmall}" Height="30" Margin="10,0,0,0"/>
                                        </StackPanel>
                                    </Grid>
                                </StackPanel>
                            </Border>

                            <TextBlock Text="两个键可以绑成同一个；卖错了，过程中再按一下立即打断本轮。"
                                       FontSize="11.5" Foreground="#6F7B90" Margin="2,7,0,14" TextWrapping="Wrap"/>

                            <Grid Margin="0,0,0,10">
                                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                    <Border Width="4" Height="16" Background="#4F8EF7" CornerRadius="2"
                                            VerticalAlignment="Center" Margin="0,0,10,0"/>
                                    <TextBlock Text="小窗显示位置" FontSize="15" FontWeight="SemiBold"
                                               Foreground="#EDF2F9" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Grid>

                            <Border Background="#151B24" CornerRadius="8" Padding="16,10"
                                    BorderBrush="#283142" BorderThickness="1" Margin="0,0,0,12">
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
                                      Content="提示：打开/收起小窗时显示提示"
                                      Style="{StaticResource ModernCheckBox}"/>

                            <Border Height="1" Background="#232B38" Margin="0,14,0,12"/>

                            <Border Background="#172132" CornerRadius="9" BorderBrush="#334C72" BorderThickness="1" Padding="15,11">
                                <Grid>
                                    <Grid.RowDefinitions>
                                        <RowDefinition Height="Auto"/>
                                        <RowDefinition Height="Auto"/>
                                    </Grid.RowDefinitions>
                                    <Grid Grid.Row="0">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="Auto"/>
                                            <ColumnDefinition Width="*"/>
                                            <ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Grid.Column="0" Text="Lin-AxiomSight" FontSize="15" FontWeight="SemiBold" Foreground="#F5F9FF" VerticalAlignment="Center"/>
                                        <TextBlock Grid.Column="1" FontSize="13" Foreground="#D6E2F3" Margin="18,0,14,0"
                                                   HorizontalAlignment="Right" VerticalAlignment="Center">
                                            <Run Text="觉得好用？去 GitHub 点个 "/><Run Text="Star" FontWeight="SemiBold" Foreground="#F2C65C"/><Run Text=" 支持一下"/>
                                        </TextBlock>
                                        <Button x:Name="BtnGitHub" Grid.Column="2" Content="GitHub ↗" VerticalAlignment="Center" Height="30"
                                                Background="#1D2A40" Foreground="#9AC2FF" BorderBrush="#34558A" BorderThickness="1"
                                                Padding="12,0" FontSize="12.5" FontWeight="SemiBold" Cursor="Hand"
                                                ToolTip="打开 GitHub 仓库，点右上角 Star 支持作者">
                                            <Button.Template>
                                                <ControlTemplate TargetType="Button">
                                                    <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="6"
                                                            BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"
                                                            Padding="{TemplateBinding Padding}">
                                                        <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                                    </Border>
                                                    <ControlTemplate.Triggers>
                                                        <Trigger Property="IsMouseOver" Value="True">
                                                            <Setter TargetName="bd" Property="Background" Value="#263A59"/>
                                                            <Setter TargetName="bd" Property="BorderBrush" Value="#4F7BC4"/>
                                                            <Setter Property="Foreground" Value="#FFFFFF"/>
                                                        </Trigger>
                                                    </ControlTemplate.Triggers>
                                                </ControlTemplate>
                                            </Button.Template>
                                        </Button>
                                    </Grid>
                                    <TextBlock Grid.Row="1" Margin="0,7,0,0" TextTrimming="CharacterEllipsis">
                                        <Run Text="github.com/Lin-AxiomSight/LinPivot-Delta-TradeHelper" FontFamily="Cascadia Mono, Consolas" FontSize="10.5" Foreground="#7E93B1"/><Run Text="  ·  v0.4.0  ·  MIT License" FontSize="10.5" Foreground="#7E91AD"/>
                                    </TextBlock>
                                </Grid>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>
                </Grid>
            </Grid>

            <Border Grid.Row="3" BorderBrush="#202733" BorderThickness="0,1,0,0" Background="#0B0F15">
                <Grid Margin="24,13,24,13">
                    <TextBlock x:Name="TxtDirtyHint" Text="有未保存的修改" Foreground="#E8B95A" FontSize="12.5"
                               VerticalAlignment="Center" HorizontalAlignment="Left" Visibility="Collapsed"/>
                    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                        <Button x:Name="BtnSave" Content="保存配置"
                                Style="{StaticResource SecondaryButton}" Margin="0,0,12,0"/>
                        <Ellipse x:Name="BreathDot" Width="8" Height="8" Fill="#4CAF50"
                                 VerticalAlignment="Center" Margin="0,0,10,0" Visibility="Collapsed"/>
                        <Button x:Name="BtnStart" Content="启动售卖" Style="{StaticResource PrimaryButton}" ToolTipService.ShowOnDisabled="True"/>
                    </StackPanel>
                </Grid>
            </Border>
        </Grid>
    </Border>
</Window>
"@

$xamlModeSelect = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="选择拾取模式" Width="480" Height="326"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize">
    <Border Background="#1A1D24" CornerRadius="10" BorderBrush="#3A4356" BorderThickness="1">
        <Border.Effect><DropShadowEffect BlurRadius="26" ShadowDepth="5" Opacity="0.65" Color="Black"/></Border.Effect>
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="50"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="60"/>
            </Grid.RowDefinitions>

            <Grid Grid.Row="0">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="22,0,0,0">
                    <Border Width="4" Height="16" Background="#4F8EF7" CornerRadius="2" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <TextBlock x:Name="TxtModeTitle" Text="选择坐标拾取模式" FontSize="15" FontWeight="SemiBold" Foreground="#FFFFFF" VerticalAlignment="Center"/>
                </StackPanel>
            </Grid>
            <Border Grid.Row="0" Height="1" Background="#2A303D" VerticalAlignment="Bottom"/>

            <StackPanel Grid.Row="1" Margin="22,16,22,0">
                <Button x:Name="BtnModeExact" Height="82" Margin="0,0,0,12" Background="#232936" BorderBrush="#3D4759" BorderThickness="1" Cursor="Hand">
                    <Button.Template>
                        <ControlTemplate TargetType="Button">
                            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="8" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
                                <Grid Margin="16,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="44"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Border Width="36" Height="36" CornerRadius="8" Background="#22344F" HorizontalAlignment="Left" VerticalAlignment="Center">
                                        <Grid Width="22" Height="22">
                                            <Ellipse Width="14" Height="14" Stroke="#7FB4FF" StrokeThickness="1.6" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                            <Path Data="M11,1 L11,7 M11,15 L11,21 M1,11 L7,11 M15,11 L21,11" Stroke="#7FB4FF" StrokeThickness="1.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                                            <Ellipse Width="4" Height="4" Fill="#EAF3FF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                        </Grid>
                                    </Border>
                                    <StackPanel Grid.Column="1" Margin="12,0,0,0" VerticalAlignment="Center">
                                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                            <TextBlock Text="精准模式" FontSize="15.5" FontWeight="SemiBold" Foreground="#F0F2F6" VerticalAlignment="Center"/>
                                            <Border Background="#24406B" CornerRadius="4" Padding="7,2" Margin="8,0,0,0" VerticalAlignment="Center">
                                                <TextBlock Text="推荐" FontSize="11" Foreground="#9CC6FF" FontWeight="SemiBold"/>
                                            </Border>
                                        </StackPanel>
                                        <TextBlock Text="配置方便，不容易出错" FontSize="13" Foreground="#9BA7BB" Margin="0,6,0,0"/>
                                    </StackPanel>
                                </Grid>
                            </Border>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="BorderBrush" Value="#4F8EF7"/><Setter TargetName="bd" Property="Background" Value="#2B3344"/></Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Button.Template>
                </Button>

                <Button x:Name="BtnModeRange" Height="82" Background="#232936" BorderBrush="#3D4759" BorderThickness="1" Cursor="Hand">
                    <Button.Template>
                        <ControlTemplate TargetType="Button">
                            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="8" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
                                <Grid Margin="16,0">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="44"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <Border Width="36" Height="36" CornerRadius="8" Background="#3A2F1F" HorizontalAlignment="Left" VerticalAlignment="Center">
                                        <Grid Width="22" Height="22">
                                            <Rectangle Width="19" Height="16" RadiusX="2" RadiusY="2" Stroke="#F5B85C" StrokeThickness="1.5" StrokeDashArray="2 2" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                            <Ellipse Width="3.5" Height="3.5" Fill="#FFD596" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="3,3,0,0"/>
                                            <Ellipse Width="3.5" Height="3.5" Fill="#FFD596" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                            <Ellipse Width="3.5" Height="3.5" Fill="#FFD596" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,4,3"/>
                                        </Grid>
                                    </Border>
                                    <StackPanel Grid.Column="1" Margin="12,0,0,0" VerticalAlignment="Center">
                                        <TextBlock Text="范围模式" FontSize="15.5" FontWeight="SemiBold" Foreground="#F0F2F6" VerticalAlignment="Center"/>
                                        <TextBlock Text="模仿人手随机偏移，安全更高些" FontSize="13" Foreground="#9BA7BB" Margin="0,6,0,0"/>
                                    </StackPanel>
                                </Grid>
                            </Border>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="BorderBrush" Value="#4F8EF7"/><Setter TargetName="bd" Property="Background" Value="#2B3344"/></Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Button.Template>
                </Button>
            </StackPanel>

            <Button x:Name="BtnModeCancel" Content="取消" HorizontalAlignment="Center" VerticalAlignment="Center" Grid.Row="2" Width="104" Height="32" Background="Transparent" Foreground="#9AA3B4" BorderThickness="1" BorderBrush="#3A3F4B" Cursor="Hand">
                <Button.Template>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="6" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Background" Value="#252C3A"/><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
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

        <Border x:Name="TipsBox" Width="430" Background="#F2171B23" CornerRadius="12" BorderBrush="#3B4558" BorderThickness="1" Padding="22,18,22,16" Canvas.Left="30" Canvas.Top="30">
            <Border.Effect><DropShadowEffect BlurRadius="20" ShadowDepth="4" Opacity="0.6" Color="Black"/></Border.Effect>
            <StackPanel>
                <Grid>
                    <StackPanel>
                        <TextBlock Text="随机点击范围" FontSize="18" FontWeight="SemiBold" Foreground="#FFFFFF"/>
                        <TextBlock Text="框选每次点击可能落点的范围" FontSize="12.5" Foreground="#8E99AD" Margin="0,4,0,0"/>
                    </StackPanel>
                    <Border HorizontalAlignment="Right" VerticalAlignment="Top" Background="#3A2F1F" CornerRadius="5" Padding="8,3">
                        <TextBlock Text="范围模式" FontSize="11" Foreground="#F5C06B" FontWeight="SemiBold"/>
                    </Border>
                </Grid>

                <Border Background="#2A2114" CornerRadius="7" BorderBrush="#5A4526" BorderThickness="1" Padding="10,8" Margin="0,12,0,0">
                    <TextBlock Text="范围框必须完全落在目标实际可点击的区域内，设置的范围不能大于按钮的可点击范围；框太大容易点到按钮外面。" FontSize="12" Foreground="#F5C06B" TextWrapping="Wrap"/>
                </Border>

                <Border Background="#10151D" CornerRadius="8" BorderBrush="#273142" BorderThickness="1" Padding="13,10" Margin="0,14,0,12">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock Text="当前偏移" FontSize="12" Foreground="#8E99AD" VerticalAlignment="Center"/>
                        <TextBlock x:Name="TxtLiveRange" Grid.Column="1" Text="X ±40px  ·  Y ±40px" FontSize="16" FontWeight="SemiBold" Foreground="#6FA8FF" FontFamily="Cascadia Mono, Consolas" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                    </Grid>
                </Border>

                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <StackPanel Grid.Row="0" Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,0,9">
                        <Border Background="#232D3F" BorderBrush="#334155" BorderThickness="1" CornerRadius="4" Padding="7,2">
                            <TextBlock Text="左键拖动" FontSize="11" Foreground="#C9D7EC"/>
                        </Border>
                        <TextBlock Text="移动范围框" FontSize="12.5" Foreground="#AEB8CA" Margin="8,0,0,0" VerticalAlignment="Center"/>
                    </StackPanel>
                    <StackPanel Grid.Row="0" Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,0,9">
                        <Border Background="#232D3F" BorderBrush="#334155" BorderThickness="1" CornerRadius="4" Padding="7,2">
                            <TextBlock Text="滚轮" FontSize="11" Foreground="#C9D7EC"/>
                        </Border>
                        <TextBlock Text="整体缩放" FontSize="12.5" Foreground="#AEB8CA" Margin="8,0,0,0" VerticalAlignment="Center"/>
                    </StackPanel>
                    <StackPanel Grid.Row="1" Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <Border Background="#232D3F" BorderBrush="#334155" BorderThickness="1" CornerRadius="4" Padding="7,2">
                            <TextBlock Text="Shift + 滚轮" FontSize="11" Foreground="#C9D7EC"/>
                        </Border>
                        <TextBlock Text="只调宽 X" FontSize="12.5" Foreground="#AEB8CA" Margin="8,0,0,0" VerticalAlignment="Center"/>
                    </StackPanel>
                    <StackPanel Grid.Row="1" Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <Border Background="#232D3F" BorderBrush="#334155" BorderThickness="1" CornerRadius="4" Padding="7,2">
                            <TextBlock Text="Ctrl + 滚轮" FontSize="11" Foreground="#C9D7EC"/>
                        </Border>
                        <TextBlock Text="只调高 Y" FontSize="12.5" Foreground="#AEB8CA" Margin="8,0,0,0" VerticalAlignment="Center"/>
                    </StackPanel>
                </Grid>

                <Border Height="1" Background="#2A3343" Margin="0,14,0,12"/>
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <Button x:Name="BtnRangeCancel" Grid.Column="1" Content="取消  Esc" Width="96" Height="34" Margin="0,0,10,0"
                            Background="Transparent" Foreground="#9AA3B4" BorderBrush="#3A4356" BorderThickness="1" Cursor="Hand" FontSize="13">
                        <Button.Template>
                            <ControlTemplate TargetType="Button">
                                <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
                                    <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Border>
                                <ControlTemplate.Triggers>
                                    <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Background" Value="#252C3A"/><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
                                </ControlTemplate.Triggers>
                            </ControlTemplate>
                        </Button.Template>
                    </Button>
                    <Button x:Name="BtnRangeConfirm" Grid.Column="2" Content="确认  F9" Width="106" Height="34"
                            Background="#3A7AF0" Foreground="#FFFFFF" BorderThickness="0" Cursor="Hand" FontSize="13" FontWeight="SemiBold">
                        <Button.Template>
                            <ControlTemplate TargetType="Button">
                                <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7">
                                    <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Border>
                                <ControlTemplate.Triggers>
                                    <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Background" Value="#4A87F5"/></Trigger>
                                    <Trigger Property="IsPressed" Value="True"><Setter TargetName="bd" Property="Background" Value="#326CD9"/></Trigger>
                                </ControlTemplate.Triggers>
                            </ControlTemplate>
                        </Button.Template>
                    </Button>
                </Grid>
            </StackPanel>
        </Border>
    </Canvas>
</Window>
"@

$xamlStatus = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="麟枢" Width="196" Height="224" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize" ShowActivated="False">
    <Window.Resources>
        <Style x:Key="CapButton" TargetType="Button">
            <Setter Property="Foreground" Value="#A9BBD2"/>
            <Setter Property="Background" Value="#1A283B"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Height" Value="28"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7"
                                BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="0">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bd" Property="Opacity" Value="0.82"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="FooterButton" TargetType="Button">
            <Setter Property="Foreground" Value="#C9DAEF"/>
            <Setter Property="Background" Value="#17263A"/>
            <Setter Property="BorderBrush" Value="#304966"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Height" Value="30"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7"
                                BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#243B57"/>
                                <Setter TargetName="bd" Property="BorderBrush" Value="#4C6E97"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bd" Property="Opacity" Value="0.8"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>
    <Grid>
        <!-- 阴影单独放在底层，内容层不套 Effect，避免 WPF 把整棵控件树栅格化成“雾蒙蒙”的发虚字 -->
        <Border x:Name="ShadowLayer" Margin="7" CornerRadius="15" Background="#FF0E1520">
            <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="3" Opacity="0.55" Color="Black"/></Border.Effect>
        </Border>
        <Border x:Name="RootBorder" Margin="7" CornerRadius="14" BorderBrush="#E64F8EF7" BorderThickness="1.2">
            <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                    <GradientStop Color="#FF1D2A3E" Offset="0"/>
                    <GradientStop Color="#FF101823" Offset="1"/>
                </LinearGradientBrush>
            </Border.Background>
            <Grid Margin="12,9,12,10">
                <Grid.RowDefinitions>
                    <RowDefinition Height="24"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>

                <Grid x:Name="DragHeader" Grid.Row="0" Background="Transparent" Height="24">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <Image x:Name="StatusLogo" Width="16" Height="16" Stretch="Uniform"
                               RenderOptions.BitmapScalingMode="HighQuality" VerticalAlignment="Center" Margin="0,0,5,0"/>
                        <TextBlock Text="麟枢" FontSize="15" FontWeight="SemiBold" Foreground="#EAF2FF" FontFamily="Microsoft YaHei UI"/>
                        <TextBlock Text="LinPivot" FontSize="8.5" Foreground="#8597B0" VerticalAlignment="Bottom" Margin="6,0,0,2" FontFamily="Cascadia Mono, Consolas"/>
                    </StackPanel>
                    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                        <Ellipse x:Name="StatusDot" Width="6" Height="6" Fill="#5E687D" VerticalAlignment="Center" Margin="0,0,5,0"/>
                        <TextBlock x:Name="TxtState" Text="待命" FontSize="10.5" Foreground="#A8B6CA" VerticalAlignment="Center"/>
                    </StackPanel>
                </Grid>

                <Grid Grid.Row="1">
                    <StackPanel VerticalAlignment="Center">
                        <Border Background="#0E1622" BorderBrush="#26364C" BorderThickness="1" CornerRadius="10"
                                Padding="2" Height="34">
                            <Grid x:Name="CapsulePanel"/>
                        </Border>

                        <Border Background="#0F1724" BorderBrush="#223247" BorderThickness="1" CornerRadius="9"
                                Margin="0,10,0,0" Height="56">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="1"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <StackPanel Grid.Column="0" HorizontalAlignment="Center" VerticalAlignment="Center">
                                    <TextBlock Text="耗时" FontSize="10" Foreground="#8494AB" HorizontalAlignment="Center"/>
                                    <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,3,0,0">
                                        <TextBlock x:Name="StatRunTime" Text="0" FontSize="14" FontWeight="SemiBold"
                                                   Foreground="#F5F9FF" FontFamily="Cascadia Mono, Consolas"/>
                                        <TextBlock Text=" ms" FontSize="9.5" Foreground="#8494AB" VerticalAlignment="Bottom" Margin="0,0,0,2"/>
                                    </StackPanel>
                                </StackPanel>
                                <Border Grid.Column="1" Width="1" Background="#223247" Margin="0,11"/>
                                <StackPanel Grid.Column="2" HorizontalAlignment="Center" VerticalAlignment="Center">
                                    <TextBlock Text="已操作" FontSize="10" Foreground="#8494AB" HorizontalAlignment="Center"/>
                                    <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,3,0,0">
                                        <TextBlock x:Name="StatSoldCount" Text="0" FontSize="14" FontWeight="SemiBold"
                                                   Foreground="#F5F9FF" FontFamily="Cascadia Mono, Consolas"/>
                                        <TextBlock Text=" 次" FontSize="9.5" Foreground="#8494AB" VerticalAlignment="Bottom" Margin="0,0,0,2"/>
                                    </StackPanel>
                                </StackPanel>
                            </Grid>
                        </Border>
                    </StackPanel>

                    <!-- 透明大热区：覆盖标题栏以下、底部按钮以上的整块左右两半 -->
                    <Grid x:Name="CapsuleHitGrid"/>
                </Grid>

                <Grid Grid.Row="2">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="6"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>
                    <Button x:Name="BtnCfg" Grid.Column="0" Content="主界面" Style="{StaticResource FooterButton}"
                            HorizontalAlignment="Stretch" ToolTip="打开主界面（售卖暂停，回来点「启动售卖」）"/>
                    <Button x:Name="BtnMin" Grid.Column="2" Content="收起" Style="{StaticResource FooterButton}"
                            HorizontalAlignment="Stretch" ToolTip="收起小窗并暂停售卖，可用唤起热键重新打开"/>
                </Grid>
            </Grid>
        </Border>
    </Grid>
</Window>
"@

$xamlHint = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="麟枢" Width="460" Height="64" WindowStyle="None" AllowsTransparency="True"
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
        Title="麟枢 · 坐标拾取引导" Width="660" Height="330"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" WindowStartupLocation="Manual" ShowInTaskbar="False" ResizeMode="NoResize">
    <Border Background="#F5161920" CornerRadius="10" BorderBrush="#44506A" BorderThickness="1">
        <Border.Effect><DropShadowEffect BlurRadius="26" ShadowDepth="6" Opacity="0.7" Color="Black"/></Border.Effect>
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="46"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="48"/>
            </Grid.RowDefinitions>
            <Grid Grid.Row="0">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="20,0,0,0">
                    <Border Width="4" Height="16" Background="#4F8EF7" CornerRadius="2"
                            VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <TextBlock x:Name="PickupTitle" Text="坐标拾取引导" FontSize="14" FontWeight="SemiBold"
                               Foreground="#FFFFFF" VerticalAlignment="Center"/>
                    <TextBlock x:Name="PickupStep" Text="坐标 1/5" FontSize="12" Foreground="#8B94A7" Margin="12,0,0,0" VerticalAlignment="Center"/>
                </StackPanel>
                <Button x:Name="BtnPickupClose" Content="×"
                        HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,14,0"
                        Width="28" Height="28" FontSize="18"
                        Background="Transparent" Foreground="#8B94A7" BorderThickness="0" Cursor="Hand">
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
            <Border Grid.Row="0" Height="1" Background="#2A303D" VerticalAlignment="Bottom"/>

            <Grid Grid.Row="1" Margin="20,14,20,10">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="278"/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0" Margin="0,0,18,0">
                    <TextBlock x:Name="PickupLabel" Text="上架按钮" FontSize="21" FontWeight="Bold" Foreground="#FFFFFF"/>
                    <TextBlock x:Name="PickupPrompt" Text="把鼠标停在目标正中央" FontSize="13.5" Foreground="#CDD3DF"
                               TextWrapping="Wrap" LineHeight="21" Margin="0,8,0,0"/>
                    <Border Background="#B0101319" CornerRadius="6" Padding="12,8"
                            BorderBrush="#2A303D" BorderThickness="1" Margin="0,10,0,0">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Text="当前鼠标坐标" FontSize="11" Foreground="#8B94A7" VerticalAlignment="Center"/>
                            <TextBlock x:Name="PickupCoord" Text="(-, -)" FontFamily="Cascadia Mono, Consolas"
                                       FontSize="14" Foreground="#8FB7FF" Margin="12,0,0,0"/>
                        </StackPanel>
                    </Border>
                    <TextBlock Text="鼠标停在目标正中央，不要点击；停稳后按 F9 确认。"
                               FontSize="12" Foreground="#8B94A7" Margin="0,8,0,0" TextWrapping="Wrap"/>
                </StackPanel>
                <Border Grid.Column="1" x:Name="GuideWrap" Background="#101319" CornerRadius="6"
                        BorderBrush="#2E3646" BorderThickness="1" Padding="6">
                    <StackPanel>
                        <Image x:Name="GuideImage" Height="132" Stretch="Uniform"/>
                        <TextBlock x:Name="GuideCaption" Text="" FontSize="11" Foreground="#96A0B4"
                                   TextAlignment="Center" TextWrapping="Wrap" Margin="0,6,0,0"/>
                    </StackPanel>
                </Border>
            </Grid>

            <Border Grid.Row="2" Background="#12151B" CornerRadius="0,0,10,10" BorderBrush="#2A303D" BorderThickness="0,1,0,0">
                <Grid Margin="20,0">
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <Border Background="#1F2A3F" CornerRadius="4" BorderBrush="#4F8EF7" BorderThickness="1" Padding="7,3">
                            <TextBlock Text="F9" FontSize="12" FontWeight="Bold" Foreground="#8FB7FF"/>
                        </Border>
                        <TextBlock Text="确认当前点" FontSize="12" Foreground="#CDD3DF" Margin="6,0,16,0" VerticalAlignment="Center"/>
                        <Border Background="#222630" CornerRadius="4" BorderBrush="#3E4759" BorderThickness="1" Padding="7,3">
                            <TextBlock Text="F7" FontSize="12" FontWeight="Bold" Foreground="#AEB6C6"/>
                        </Border>
                        <TextBlock Text="上一步" FontSize="12" Foreground="#9AA3B4" Margin="6,0,16,0" VerticalAlignment="Center"/>
                        <Border Background="#222630" CornerRadius="4" BorderBrush="#3E4759" BorderThickness="1" Padding="7,3">
                            <TextBlock Text="Esc" FontSize="12" FontWeight="Bold" Foreground="#AEB6C6"/>
                        </Border>
                        <TextBlock Text="取消" FontSize="12" Foreground="#9AA3B4" Margin="6,0,0,0" VerticalAlignment="Center"/>
                    </StackPanel>
                    <Button x:Name="BtnPickupPrev" Content="← 上一步" HorizontalAlignment="Right" VerticalAlignment="Center"
                            Width="86" Height="28" FontSize="12" Cursor="Hand"
                            Background="#252C3A" Foreground="#D5DAE4" BorderBrush="#44506A" BorderThickness="1">
                        <Button.Template>
                            <ControlTemplate TargetType="Button">
                                <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="5"
                                        BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1">
                                    <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Border>
                                <ControlTemplate.Triggers>
                                    <Trigger Property="IsMouseOver" Value="True">
                                        <Setter TargetName="bd" Property="Background" Value="#333D50"/>
                                    </Trigger>
                                    <Trigger Property="IsEnabled" Value="False">
                                        <Setter TargetName="bd" Property="Opacity" Value="0.35"/>
                                    </Trigger>
                                </ControlTemplate.Triggers>
                            </ControlTemplate>
                        </Button.Template>
                    </Button>
                </Grid>
            </Border>
        </Grid>
    </Border>
</Window>
"@

$xamlUnsaved = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="未保存的修改" Width="430" Height="212"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize" ShowInTaskbar="False" Topmost="True">
    <Window.Resources>
        <Style x:Key="DlgBtn" TargetType="Button">
            <Setter Property="Background" Value="#232B38"/>
            <Setter Property="Foreground" Value="#D5DDEA"/>
            <Setter Property="BorderBrush" Value="#3C4A60"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7"
                                BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#2E3A4D"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="DlgDanger" TargetType="Button" BasedOn="{StaticResource DlgBtn}">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#E8928A"/>
            <Setter Property="BorderBrush" Value="#6B3A38"/>
        </Style>
        <Style x:Key="DlgPrimary" TargetType="Button" BasedOn="{StaticResource DlgBtn}">
            <Setter Property="Background" Value="#3A7AF0"/>
            <Setter Property="Foreground" Value="#FFFFFF"/>
            <Setter Property="BorderBrush" Value="#3A7AF0"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
        </Style>
    </Window.Resources>
    <Border Background="#1A1F29" CornerRadius="12" BorderBrush="#3C475A" BorderThickness="1">
        <Border.Effect><DropShadowEffect BlurRadius="24" ShadowDepth="5" Opacity="0.6" Color="Black"/></Border.Effect>
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="*"/>
                <RowDefinition Height="62"/>
            </Grid.RowDefinitions>
            <StackPanel Margin="26,20,26,0">
                <StackPanel Orientation="Horizontal">
                    <Border Width="4" Height="18" Background="#F5C542" CornerRadius="2" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <TextBlock Text="有未保存的修改" FontSize="17" FontWeight="SemiBold" Foreground="#FFFFFF" VerticalAlignment="Center"/>
                </StackPanel>
                <TextBlock Text="当前修改还没有写入配置文件。要先保存再退出吗？" FontSize="13" Foreground="#AEB8CA"
                           Margin="14,10,0,0" TextWrapping="Wrap" LineHeight="20"/>
            </StackPanel>
            <Border Grid.Row="1" Background="#151922" CornerRadius="0,0,12,12" BorderBrush="#2A3342" BorderThickness="0,1,0,0">
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,22,0">
                    <Button x:Name="BtnUnsavedCancel" Content="取消" Width="76" Height="34" Style="{StaticResource DlgBtn}" Margin="0,0,10,0"/>
                    <Button x:Name="BtnUnsavedDiscard" Content="不保存退出" Width="104" Height="34" Style="{StaticResource DlgDanger}" Margin="0,0,10,0"/>
                    <Button x:Name="BtnUnsavedSave" Content="保存并退出" Width="104" Height="34" Style="{StaticResource DlgPrimary}"/>
                </StackPanel>
            </Border>
        </Grid>
    </Border>
</Window>
"@

$xamlHotkeySetup = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="绑定售卖按键" Width="480" Height="288"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize" ShowInTaskbar="False" Topmost="True">
    <Window.Resources>
        <Style x:Key="DlgBtn" TargetType="Button">
            <Setter Property="Background" Value="#232B38"/>
            <Setter Property="Foreground" Value="#D5DDEA"/>
            <Setter Property="BorderBrush" Value="#3C4A60"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7"
                                BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#2E3A4D"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bd" Property="Opacity" Value="0.4"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="DlgPrimary" TargetType="Button" BasedOn="{StaticResource DlgBtn}">
            <Setter Property="Background" Value="#3A7AF0"/>
            <Setter Property="Foreground" Value="#FFFFFF"/>
            <Setter Property="BorderBrush" Value="#3A7AF0"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7"
                                BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#4A87F5"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bd" Property="Opacity" Value="0.35"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>
    <Border Background="#1A1F29" CornerRadius="12" BorderBrush="#3C475A" BorderThickness="1">
        <Border.Effect><DropShadowEffect BlurRadius="24" ShadowDepth="5" Opacity="0.6" Color="Black"/></Border.Effect>
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="*"/>
                <RowDefinition Height="62"/>
            </Grid.RowDefinitions>
            <StackPanel Margin="26,19,26,0">
                <StackPanel Orientation="Horizontal">
                    <Border Width="4" Height="18" Background="#4F8EF7" CornerRadius="2" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <TextBlock Text="开始前，先绑定按键" FontSize="17" FontWeight="SemiBold" Foreground="#FFFFFF" VerticalAlignment="Center"/>
                </StackPanel>
                <Border Background="#141A24" CornerRadius="8" BorderBrush="#2B384C" BorderThickness="1" Padding="14,2" Margin="0,14,0,0">
                    <StackPanel>
                        <Grid Height="46">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Grid.Column="0" Text="售卖 / 执行" FontSize="13.5" Foreground="#D6DEEB" VerticalAlignment="Center"/>
                            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                <Border Background="#212B3B" CornerRadius="5" MinWidth="70" Height="28" Padding="8,0"
                                        BorderBrush="#37465C" BorderThickness="1">
                                    <TextBlock x:Name="TxtSetupSellKey" Text="未绑定" FontSize="12" FontWeight="SemiBold"
                                               Foreground="#F0C76A" HorizontalAlignment="Center" VerticalAlignment="Center"
                                               FontFamily="Cascadia Mono, Consolas, Microsoft YaHei UI"/>
                                </Border>
                                <Button x:Name="BtnSetupSell" Content="绑定按键" Style="{StaticResource DlgBtn}"
                                        Width="88" Height="30" Margin="8,0,0,0"/>
                            </StackPanel>
                        </Grid>
                        <Border Height="1" Background="#222D3D"/>
                        <Grid Height="46">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Grid.Column="0" Text="紧急停止" FontSize="13.5" Foreground="#D6DEEB" VerticalAlignment="Center"/>
                            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                <Border Background="#212B3B" CornerRadius="5" MinWidth="70" Height="28" Padding="8,0"
                                        BorderBrush="#37465C" BorderThickness="1">
                                    <TextBlock x:Name="TxtSetupStopKey" Text="未绑定" FontSize="12" FontWeight="SemiBold"
                                               Foreground="#F0C76A" HorizontalAlignment="Center" VerticalAlignment="Center"
                                               FontFamily="Cascadia Mono, Consolas, Microsoft YaHei UI"/>
                                </Border>
                                <Button x:Name="BtnSetupStop" Content="绑定按键" Style="{StaticResource DlgBtn}"
                                        Width="88" Height="30" Margin="8,0,0,0"/>
                            </StackPanel>
                        </Grid>
                    </StackPanel>
                </Border>

                <Border Background="#232015" BorderBrush="#574A24" BorderThickness="1" CornerRadius="7" Padding="11,8" Margin="0,10,0,0">
                    <TextBlock Text="两个键可以绑成同一个；卖错了，过程中再按一下立即打断本轮。"
                               FontSize="12.5" Foreground="#E6D3A0" TextWrapping="Wrap" LineHeight="19"/>
                </Border>
            </StackPanel>
            <Border Grid.Row="1" Background="#151922" CornerRadius="0,0,12,12" BorderBrush="#2A3342" BorderThickness="0,1,0,0">
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,22,0">
                    <Button x:Name="BtnSetupCancel" Content="稍后再说" Width="90" Height="34" Style="{StaticResource DlgBtn}" Margin="0,0,10,0"/>
                    <Button x:Name="BtnSetupStart" Content="绑定完成并启动" Width="128" Height="34" Style="{StaticResource DlgPrimary}" IsEnabled="False"/>
                </StackPanel>
            </Border>
        </Grid>
    </Border>
</Window>
"@

$script:MainWindow   = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlMain)))
$script:StatusWindow = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlStatus)))
Set-WindowBrandImages $script:MainWindow
Set-WindowBrandImages $script:StatusWindow
$script:HintWindow   = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlHint)))
#endregion

#region ---------- 9. UI 初始化 ----------
$script:StatusWindow.Add_IsVisibleChanged({ Register-AllHotkeys })

# 悬浮小窗：不抢焦点（WS_EX_NOACTIVATE + WM_MOUSEACTIVATE 返回 MA_NOACTIVATE）
$script:StatusHwndSource = $null
$script:StatusWindow.Add_SourceInitialized({
    try {
        $helper = New-Object System.Windows.Interop.WindowInteropHelper($script:StatusWindow)
        $hwnd = $helper.Handle
        if ($hwnd -ne [IntPtr]::Zero) {
            $ex = [Native]::GetWindowLongPtr($hwnd, -20).ToInt64()
            $ex = $ex -bor 0x08000000 -bor 0x00000080
            [Native]::SetWindowLongPtr($hwnd, -20, [IntPtr]$ex) | Out-Null
            $script:StatusHwndSource = [System.Windows.Interop.HwndSource]::FromHwnd($hwnd)
            $script:StatusHwndSource.AddHook([System.Windows.Interop.HwndSourceHook]{
                param($h, $msg, $wParam, $lParam, [ref]$handled)
                if ($msg -eq 0x0021) { $handled.Value = $true; return [IntPtr]3 }
                $handled.Value = $false
                return [IntPtr]::Zero
            })
        }
    } catch {}
})

# 不抢焦点的拖动（不用 DragMove，避免点标题时激活窗口）
$script:StatusDrag = $null
$script:StatusDragHeader = $script:StatusWindow.FindName("DragHeader")
$script:StatusDragHeader.Add_MouseLeftButtonDown({
    param($s, $e)
    if ($e.ChangedButton -eq [System.Windows.Input.MouseButton]::Left) {
        $pt = New-Object Native+POINT
        [Native]::GetCursorPos([ref]$pt) | Out-Null
        $script:StatusDrag = @{ StartX = $pt.X; StartY = $pt.Y; Left = $script:StatusWindow.Left; Top = $script:StatusWindow.Top }
        $script:StatusDragHeader.CaptureMouse() | Out-Null
        $e.Handled = $true
    }
})
$script:StatusDragHeader.Add_MouseMove({
    param($s, $e)
    if ($script:StatusDrag) {
        $pt = New-Object Native+POINT
        [Native]::GetCursorPos([ref]$pt) | Out-Null
        $dpi = [System.Windows.Media.VisualTreeHelper]::GetDpi($script:StatusWindow)
        $sx = if ($dpi.DpiScaleX -gt 0) { $dpi.DpiScaleX } else { 1.0 }
        $sy = if ($dpi.DpiScaleY -gt 0) { $dpi.DpiScaleY } else { 1.0 }
        $script:StatusWindow.Left = $script:StatusDrag.Left + (($pt.X - $script:StatusDrag.StartX) / $sx)
        $script:StatusWindow.Top  = $script:StatusDrag.Top  + (($pt.Y - $script:StatusDrag.StartY) / $sy)
    }
})
$script:StatusDragHeader.Add_MouseLeftButtonUp({
    if ($script:StatusDrag) {
        $script:StatusDrag = $null
        try { $script:StatusDragHeader.ReleaseMouseCapture() } catch {}
    }
})
$script:MainWindow.FindName("HeaderBar").Add_MouseLeftButtonDown({
    param($s, $e)
    $ancestor = $e.OriginalSource
    while ($ancestor -and $ancestor -ne $s) {
        if ($ancestor -is [System.Windows.Controls.Button]) { return }
        try { $ancestor = [System.Windows.Media.VisualTreeHelper]::GetParent($ancestor) } catch { return }
    }
    try { $script:MainWindow.DragMove() } catch {}
})

$script:MainWindow.FindName("BtnCloseMain").Add_Click({ Request-AppExit })
$script:MainWindow.Add_Closing({
    param($s, $e)
    if (-not $script:AllowClose -and $script:UiDirty -and -not $script:UnsavedDialogOpen) {
        $e.Cancel = $true
        if (-not $script:UnsavedDialogPending) {
            $script:UnsavedDialogPending = $true
            $s.Dispatcher.BeginInvoke([Action]{
                $script:UnsavedDialogPending = $false
                Confirm-UnsavedClose
            }) | Out-Null
        }
    }
})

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
        $hintW = [double]$script:HintWindow.Width
        $script:HintWindow.Left = ($screenW - $hintW) / 2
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

function Confirm-UnsavedClose {
    if ($script:UnsavedDialogOpen) { return }
    $script:UnsavedDialogOpen = $true
    $script:UnsavedDialogWindow = $null
    try {
        $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlUnsaved)))
        $script:UnsavedDialogWindow = $w
        if ($script:MainWindow.IsVisible) {
            $w.Owner = $script:MainWindow
            $w.WindowStartupLocation = "CenterOwner"
        } else {
            $w.WindowStartupLocation = "CenterScreen"
        }
        $script:UnsavedChoice = "cancel"
        $w.FindName("BtnUnsavedSave").Add_Click({
            $script:UnsavedChoice = "save"
            if ($script:UnsavedDialogWindow) { $script:UnsavedDialogWindow.Close() }
        })
        $w.FindName("BtnUnsavedDiscard").Add_Click({
            $script:UnsavedChoice = "discard"
            if ($script:UnsavedDialogWindow) { $script:UnsavedDialogWindow.Close() }
        })
        $w.FindName("BtnUnsavedCancel").Add_Click({
            $script:UnsavedChoice = "cancel"
            if ($script:UnsavedDialogWindow) { $script:UnsavedDialogWindow.Close() }
        })
        $w.Add_KeyDown({
            param($s, $e)
            if ($e.Key -eq [System.Windows.Input.Key]::Escape) {
                $script:UnsavedChoice = "cancel"
                if ($script:UnsavedDialogWindow) { $script:UnsavedDialogWindow.Close() }
            } elseif ($e.Key -eq [System.Windows.Input.Key]::Enter) {
                $script:UnsavedChoice = "save"
                if ($script:UnsavedDialogWindow) { $script:UnsavedDialogWindow.Close() }
            }
        })
        $w.ShowDialog() | Out-Null
    } catch {} finally {
        $script:UnsavedDialogOpen = $false
        $script:UnsavedDialogWindow = $null
    }
    if ($script:UnsavedChoice -eq "save") {
        Read-UI
        Save-Config
        Set-UiDirty $false
        $script:AllowClose = $true
        [System.Windows.Application]::Current.Shutdown()
    } elseif ($script:UnsavedChoice -eq "discard") {
        $script:AllowClose = $true
        [System.Windows.Application]::Current.Shutdown()
    }
}

function Request-AppExit {
    if ($script:UnsavedDialogOpen -or $script:UnsavedDialogPending) { return }
    if ($script:UiDirty) { Confirm-UnsavedClose; return }
    $script:AllowClose = $true
    [System.Windows.Application]::Current.Shutdown()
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
function Update-SchemeCapsules {
    if (-not $script:SchemeCapsules) { return }
    foreach ($sch in $script:SchemeDefs) {
        $btn = $script:SchemeCapsules[$sch.Id]
        if (-not $btn) { continue }
        if ($sch.Id -eq $script:ActiveSchemeId) {
            $btn.Background = New-Brush $sch.Color
            $btn.Foreground = New-Brush $sch.ActiveForeground
            $btn.BorderBrush = [System.Windows.Media.Brushes]::Transparent
        } else {
            $btn.Background = New-Brush "#1A283B"
            $btn.Foreground = New-Brush "#A9BBD2"
            $btn.BorderBrush = [System.Windows.Media.Brushes]::Transparent
        }
    }
    if ($script:SchemeHitZones) {
        foreach ($sch in $script:SchemeDefs) {
            $zone = $script:SchemeHitZones[$sch.Id]
            if ($zone) {
                $zone.Background = [System.Windows.Media.Brushes]::Transparent
                if ($sch.Id -eq $script:ActiveSchemeId) { $zone.ToolTip = $null }
                else { $zone.ToolTip = "点击切换到 $($sch.Name)" }
            }
        }
    }
    $root = $script:StatusWindow.FindName("RootBorder")
    if ($root) {
        $def = Get-SchemeDef $script:ActiveSchemeId
        $ring = if ($def.Ring) { [string]$def.Ring } else { "#E64F8EF7" }
        $root.BorderBrush = New-Brush $ring
    }
}

function Switch-ActiveScheme([string]$id) {
    if ($script:State -eq "Running") { Show-Toast "执行中，无法切换方案"; return }
    if ($id -eq $script:ActiveSchemeId) { return }
    $def = $null
    foreach ($sch in $script:SchemeDefs) { if ($sch.Id -eq $id) { $def = $sch; break } }
    if (-not $def) { return }
    Read-UI
    # 主界面页签与小窗胶囊共用同一个“当前方案”，切了就是当前，避免看到 A 实际卖 B
    $script:ActiveSchemeId = $id
    $script:EditingScheme = $id
    $script:Config.ActiveScheme = $id
    if ($script:SchemeTabs -and $script:SchemeTabs[$id]) {
        $script:UiBusy = $true
        $script:SchemeTabs[$id].IsChecked = $true
        $script:UiBusy = $false
    }
    Refresh-UI
    Save-Config
    Set-UiDirty $false
    Show-Toast "已切换：$($def.Name)"
}

# 构建小窗胶囊（按方案数量自动平分宽度），同时构建覆盖整块左右两半的大热区
$script:SchemeCapsules = @{}
$script:SchemeHitZones = @{}
$capPanel = $script:StatusWindow.FindName("CapsulePanel")
$hitGrid = $script:StatusWindow.FindName("CapsuleHitGrid")
$hitGrid.Children.Clear()
$hitGrid.ColumnDefinitions.Clear()
$capCount = $script:SchemeDefs.Count
$capPanel.Children.Clear()
$capPanel.ColumnDefinitions.Clear()
for ($i = 0; $i -lt $capCount; $i++) {
    if ($i -gt 0) {
        $gapCol = New-Object System.Windows.Controls.ColumnDefinition
        $gapCol.Width = [System.Windows.GridLength]::new(2)
        $capPanel.ColumnDefinitions.Add($gapCol)
    }
    $col = New-Object System.Windows.Controls.ColumnDefinition
    $col.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $capPanel.ColumnDefinitions.Add($col)
}
for ($i = 0; $i -lt $capCount; $i++) {
    $col = New-Object System.Windows.Controls.ColumnDefinition
    $col.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $hitGrid.ColumnDefinitions.Add($col)
}
for ($i = 0; $i -lt $capCount; $i++) {
    $sch = $script:SchemeDefs[$i]
    $btn = New-Object System.Windows.Controls.Button
    $btn.Content = $sch.Name
    $btn.Style = $script:StatusWindow.FindResource("CapButton")
    $btn.HorizontalAlignment = "Stretch"
    $btn.VerticalAlignment = "Stretch"
    [System.Windows.Controls.Grid]::SetColumn($btn, $i * 2)
    $btn.Tag = $sch.Id
    $btn.Add_Click({
        param($s, $e)
        Switch-ActiveScheme ([string]$s.Tag)
    })
    $capPanel.Children.Add($btn) | Out-Null
    $script:SchemeCapsules[$sch.Id] = $btn

    $zone = New-Object System.Windows.Controls.Border
    $zone.Background = [System.Windows.Media.Brushes]::Transparent
    $zone.CornerRadius = [System.Windows.CornerRadius]::new(10)
    $zone.Cursor = [System.Windows.Input.Cursors]::Hand
    $zone.Tag = $sch.Id
    $zone.Add_MouseEnter({
        param($s, $e)
        if ($script:State -ne "Running" -and ([string]$s.Tag) -ne $script:ActiveSchemeId) {
            $s.Background = New-Brush "#18FFFFFF"
        }
    })
    $zone.Add_MouseLeave({
        param($s, $e)
        $s.Background = [System.Windows.Media.Brushes]::Transparent
    })
    $zone.Add_MouseLeftButtonDown({
        param($s, $e)
        $e.Handled = $true
        Switch-ActiveScheme ([string]$s.Tag)
    })
    [System.Windows.Controls.Grid]::SetColumn($zone, $i)
    $hitGrid.Children.Add($zone) | Out-Null
    $script:SchemeHitZones[$sch.Id] = $zone
}
Update-SchemeCapsules

$script:UiBusy = $false
$script:MainWindow.FindName("TabSettings").Add_Checked({
    if ($script:UiBusy) { return }
    Read-UI
    Show-Panel "Settings"
})
$script:MainWindow.FindName("BtnDismissRangeTip").Add_Click({
    $tip = $script:MainWindow.FindName("RangeDelayTip")
    if ($tip) { $tip.Visibility = "Collapsed" }
})
$script:MainWindow.FindName("BtnGitHub").Add_Click({
    try {
        Start-Process "https://github.com/Lin-AxiomSight/LinPivot-Delta-TradeHelper"
    } catch {
        Show-Toast "无法打开浏览器，请手动访问 GitHub 仓库" -DurationMs 2200
    }
})

# 用户改动任何设置/数值后标记为未保存；程序刷新界面时用 SuppressDirty 屏蔽
$script:MainWindow.FindName("ChkShowHint").Add_Click({
    if (-not $script:SuppressDirty) { Set-UiDirty $true }
})
foreach ($rbName in @("RbTopLeft", "RbTopRight", "RbCenter", "RbBottomLeft", "RbBottomRight")) {
    $script:MainWindow.FindName($rbName).Add_Checked({
        if (-not $script:SuppressDirty -and -not $script:UiBusy) { Set-UiDirty $true }
    })
}
#endregion

#region ---------- 10. 拾取（含坐标防归零修复）----------
function Show-RangeOverlay {
    $ow = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlOverlay)))

    $ow.WindowStartupLocation = "Manual"
    $ow.ResizeMode = "NoResize"
    $ow.Left = 0
    $ow.Top  = 0
    $ow.Width  = [System.Windows.SystemParameters]::PrimaryScreenWidth
    $ow.Height = [System.Windows.SystemParameters]::PrimaryScreenHeight

    $box     = $ow.FindName("RangeBox")
    $tips    = $ow.FindName("TipsBox")
    $txtLive = $ow.FindName("TxtLiveRange")
    $btnRangeConfirm = $ow.FindName("BtnRangeConfirm")
    $btnRangeCancel  = $ow.FindName("BtnRangeCancel")

    # 确认前直接读取范围框在屏幕上的实际物理像素边界，确保点击落点与看到的框完全一致
    $script:rangeCaptureValid = $false
    $script:rangePhysX = 0
    $script:rangePhysY = 0
    $script:rangePhysRX = 0
    $script:rangePhysRY = 0
    $captureRange = {
        try {
            $tl = $box.PointToScreen((New-Object System.Windows.Point(0, 0)))
            $br = $box.PointToScreen((New-Object System.Windows.Point($box.ActualWidth, $box.ActualHeight)))
            $left   = [int][math]::Round($tl.X)
            $top    = [int][math]::Round($tl.Y)
            $right  = [int][math]::Round($br.X)
            $bottom = [int][math]::Round($br.Y)
            $script:rangePhysX  = [int][math]::Round(($left + $right) / 2.0)
            $script:rangePhysY  = [int][math]::Round(($top + $bottom) / 2.0)
            $script:rangePhysRX = [int][math]::Max(0, [math]::Round(($right - $left) / 2.0))
            $script:rangePhysRY = [int][math]::Max(0, [math]::Round(($bottom - $top) / 2.0))
            $script:rangeCaptureValid = $true
        } catch {
            $script:rangeCaptureValid = $false
        }
    }

    $btnRangeConfirm.Add_Click({
        param($s, $e)
        $captureRange.Invoke()
        $script:isConfirmed = $true
        try { $script:overlayTimer.Stop() } catch {}
        $win = [System.Windows.Window]::GetWindow($s)
        if ($win) { $win.Close() }
    })
    $btnRangeCancel.Add_Click({
        param($s, $e)
        try { $script:overlayTimer.Stop() } catch {}
        $win = [System.Windows.Window]::GetWindow($s)
        if ($win) { $win.Close() }
    })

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
        # 拖拽/缩放后夹紧在屏幕范围内，避免框体跑出可视区
        $halfW = $script:curW / 2
        $halfH = $script:curH / 2
        $script:cx = [Math]::Min([Math]::Max($script:cx, $halfW), $ow.Width - $halfW)
        $script:cy = [Math]::Min([Math]::Max($script:cy, $halfH), $ow.Height - $halfH)

        [System.Windows.Controls.Canvas]::SetLeft($box, $script:cx - $halfW)
        [System.Windows.Controls.Canvas]::SetTop($box, $script:cy - $halfH)
        $box.Width  = $script:curW
        $box.Height = $script:curH

        $rx = [math]::Round(($script:curW * $script:dpiScaleX) / 2)
        $ry = [math]::Round(($script:curH * $script:dpiScaleY) / 2)
        $txtLive.Text = "X ±$rx px  ·  Y ±$ry px"
    }
    $updatePos.Invoke()

    $ow.Add_MouseLeftButtonDown({
        param($s, $e)
        $ptTips = $e.GetPosition($tips)
        if ($ptTips.X -ge 0 -and $ptTips.X -le $tips.ActualWidth -and $ptTips.Y -ge 0 -and $ptTips.Y -le $tips.ActualHeight) { return }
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
        if (-not $script:isDragging) { return }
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
            $captureRange.Invoke()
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
        if ($script:rangeCaptureValid) {
            return @{
                X      = [int]$script:rangePhysX
                Y      = [int]$script:rangePhysY
                RangeX = [int]$script:rangePhysRX
                RangeY = [int]$script:rangePhysRY
            }
        }
        # 兜底：若现场读取屏幕坐标失败，再用关闭前缓存的窗口左上角和 DPI 比例换算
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
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $script:Config.Screen.W = [int]$b.Width
    $script:Config.Screen.H = [int]$b.Height
    $sw = $script:Config.Screen.W
    $sh = $script:Config.Screen.H
    $script:MainWindow.Hide()
    $scheme = Get-SchemeDef $script:EditingScheme
    $schemeData = $script:Config.Schemes[$scheme.Id]
    $clickSteps = @($scheme.Steps | Where-Object { $_.Type -eq "click" })
    $total = $clickSteps.Count
    if ($total -le 0) { $script:MainWindow.Show(); Refresh-UI; return }

    $updatedIds = @{}
    $cancelled = $false
    for ($ci = 0; $ci -lt $total; $ci++) {
        $def = $clickSteps[$ci]
        $flowNo = 0
        for ($di = 0; $di -lt $scheme.Steps.Count; $di++) {
            if ($scheme.Steps[$di].Id -eq $def.Id) { $flowNo = $di + 1; break }
        }

        $pw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlPickup)))
        $script:PickupStepIndex = $ci
        $pw.Left = [math]::Max(0, ([System.Windows.SystemParameters]::PrimaryScreenWidth - 660) / 2)
        $pw.Top  = [math]::Max(0, ([System.Windows.SystemParameters]::PrimaryScreenHeight * 0.03))
        $pw.FindName("PickupTitle").Text   = "$($scheme.Name) · 坐标拾取引导"
        $pw.FindName("PickupStep").Text    = "坐标 $($ci + 1)/$total  ·  总流程第 $flowNo 步"
        $pw.FindName("PickupLabel").Text   = $def.Label
        $pw.FindName("PickupPrompt").Text  = $def.Prompt
        $pw.FindName("PickupCoord").Text   = "(-, -)"

        # 步骤示意图（放在 guide 子目录；不存在时自动隐藏右栏）
        $guideWrap = $pw.FindName("GuideWrap")
        $guideImg  = $pw.FindName("GuideImage")
        $guideCap  = $pw.FindName("GuideCaption")
        $guideFile = if ($def.Guide) { [string]$def.Guide } else { "" }
        $guidePath = if ($guideFile) { Join-Path $script:ScriptDir (Join-Path "guide" $guideFile) } else { "" }
        if ($guidePath -and (Test-Path -LiteralPath $guidePath)) {
            try {
                $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
                $bmp.BeginInit()
                $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
                $bmp.UriSource = [System.Uri]::new($guidePath)
                $bmp.EndInit()
                $guideImg.Source = $bmp
                if ($def.GuideCaption) { $guideCap.Text = [string]$def.GuideCaption }
            } catch { $guideWrap.Visibility = "Collapsed" }
        } else {
            $guideWrap.Visibility = "Collapsed"
        }

        $prevBtn = $pw.FindName("BtnPickupPrev")
        if ($ci -eq 0) { $prevBtn.IsEnabled = $false; $prevBtn.Opacity = 0.35 } else { $prevBtn.IsEnabled = $true; $prevBtn.Opacity = 1.0 }

        $script:PickupResult = $null
        $script:PickupActive = $true
        $script:PickupBack = $false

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
            } elseif ($script:PickupStepIndex -gt 0 -and (Test-KeyDown 0x76)) {
                $script:PickupTimer.Stop(); $script:PickupBack = $true; $script:PickupActive = $true; $pw.Close()
            }
        })
        $pw.FindName("BtnPickupClose").Add_Click({
            $script:PickupTimer.Stop(); $script:PickupActive = $false; $pw.Close()
        })
        $pw.FindName("BtnPickupPrev").Add_Click({
            if ($script:PickupStepIndex -gt 0) {
                $script:PickupTimer.Stop(); $script:PickupBack = $true; $script:PickupActive = $true; $pw.Close()
            }
        })

        Wait-KeyRelease 0x78
        Wait-KeyRelease 0x76
        $script:PickupTimer.Start()
        $pw.ShowDialog() | Out-Null
        $script:PickupTimer.Stop()

        if ($script:PickupBack) {
            if ($ci -gt 0) { $ci -= 2 }   # for 循环末尾会 +1，净效果是回到上一步
            continue
        }
        if (-not $script:PickupActive) { $cancelled = $true; break }

        if ($script:PickupResult) {
            $r = $script:PickupResult
            $oldRangeX = 0; $oldRangeY = 0
            if ($schemeData.Points.Contains($def.Id)) {
                $oldRangeX = $schemeData.Points[$def.Id].RangeX
                $oldRangeY = $schemeData.Points[$def.Id].RangeY
            }

            $finalRx = 0
            $finalRy = 0
            # 「选择最大出售数量」的滑块可点区域极小，即使选了范围模式也固定使用精准坐标
            if ($mode -eq "Range" -and -not $def.NoRange) {
                Start-Sleep -Milliseconds 100
                $rangeData = Show-RangeOverlay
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
            # Exact 模式或 NoRange 步骤：finalRx / finalRy 保持 0 —— 彻底清零

            $schemeData.Points[$def.Id] = @{
                X = $r.X; Y = $r.Y
                RangeX = $finalRx; RangeY = $finalRy
                ScreenW = $sw; ScreenH = $sh
            }
            $updatedIds[$def.Id] = $true
        }
    }

    $script:PickupActive = $false
    Save-Config
    $script:MainWindow.Show()
    Refresh-UI
    $tip = $script:MainWindow.FindName("RangeDelayTip")
    if ($tip -and -not $cancelled) {
        if ($mode -eq "Range") { $tip.Visibility = "Visible" } else { $tip.Visibility = "Collapsed" }
    }
    $cnt = $updatedIds.Count
    if ($cancelled) {
        if ($cnt -gt 0) { Show-Toast "已取消拾取 · 已确认 $cnt 个坐标已保存" -DurationMs 1900 }
        else { Show-Toast "已取消拾取" }
    } else {
        Show-Toast "$($scheme.Name) 坐标已更新 · 共 $cnt 个点" -DurationMs 1700
    }
}

function Show-ModeSelector {
    $mw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlModeSelect)))
    $mw.Owner = $script:MainWindow
    $script:MainWindow.Hide()
    $script:SelectedMode = ""

    $scheme = Get-SchemeDef $script:EditingScheme
    $mw.FindName("TxtModeTitle").Text = "坐标拾取 · $($scheme.Name)"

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

function Open-PickupFlow {
    Read-UI
    $adj = $script:ReadUiAdjusted
    $msg = $script:ReadUiAdjustMsg
    Save-Config
    Set-UiDirty $false
    if ($adj) {
        if ([string]::IsNullOrWhiteSpace($msg)) { $msg = "无效或过低的延迟已自动修正" }
        Show-Toast $msg -DurationMs 2000
    }
    Show-ModeSelector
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
    $script:SuppressDirty = $true
    $m = $script:MainWindow
    $sellKeyLbl = $m.FindName("BtnSellKey")
    $sellKeyLbl.Content = $script:Config.Hotkeys.Sell.Name
    $sellKeyLbl.Foreground = New-Brush $(if ([int]$script:Config.Hotkeys.Sell.Vk -ge 1) { "#E4E7EC" } else { "#F0C76A" })
    $stopKeyLbl = $m.FindName("BtnStopKey")
    $stopKeyLbl.Content = $script:Config.Hotkeys.Stop.Name
    $stopKeyLbl.Foreground = New-Brush $(if ([int]$script:Config.Hotkeys.Stop.Vk -ge 1) { "#E4E7EC" } else { "#F0C76A" })
    $m.FindName("BtnShowKey").Content = $script:Config.Hotkeys.Show.Name
    $m.FindName("BtnSellBind").Content = if ([int]$script:Config.Hotkeys.Sell.Vk -ge 1) { "重新绑定" } else { "绑定按键" }
    $m.FindName("BtnStopBind").Content = if ([int]$script:Config.Hotkeys.Stop.Vk -ge 1) { "重新绑定" } else { "绑定按键" }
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

    $scheme = Get-SchemeDef $script:EditingScheme
    $sd = $script:Config.Schemes[$scheme.Id]
    $title = $m.FindName("TxtSchemeTitle")
    if ($title) {
        $title.Text = "$($scheme.Name) · 操作流程"
        $title.Foreground = New-Brush "#EDF2F9"
    }
    $accentBar = $m.FindName("FlowAccentBar")
    if ($accentBar) { $accentBar.Background = New-Brush $scheme.Color }

    $list = $m.FindName("PointList")
    $list.Children.Clear()

    $stepIdx = 0
    foreach ($def in $scheme.Steps) {
        $stepIdx++
        $row = New-Object System.Windows.Controls.Grid
        $row.Height = 45
        $row.Margin = [System.Windows.Thickness]::new(18, 0, 18, 0)

        foreach ($w in @("*", "130", "55", "55", "150", "60")) {
            $cd = New-Object System.Windows.Controls.ColumnDefinition
            if ($w -eq "*") { $cd.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star) }
            else { $cd.Width = [System.Windows.GridLength]::new([double]$w) }
            $row.ColumnDefinitions.Add($cd)
        }

        $namePanel = New-Object System.Windows.Controls.StackPanel
        $namePanel.Orientation = "Horizontal"
        $namePanel.VerticalAlignment = "Center"

        $numBadge = New-Object System.Windows.Controls.Border
        $numBadge.Width = 24; $numBadge.Height = 24; $numBadge.CornerRadius = [System.Windows.CornerRadius]::new(12)
        $numBadge.Background = New-Brush "#1C2637"
        $numBadge.VerticalAlignment = "Center"
        $numBadge.Margin = [System.Windows.Thickness]::new(0, 0, 10, 0)
        $numTxt = New-Object System.Windows.Controls.TextBlock
        $numTxt.Text = [string]$stepIdx
        $numTxt.FontSize = 11; $numTxt.FontWeight = "SemiBold"
        $numTxt.Foreground = New-Brush "#8AA6D4"
        $numTxt.HorizontalAlignment = "Center"; $numTxt.VerticalAlignment = "Center"
        $numBadge.Child = $numTxt
        $namePanel.Children.Add($numBadge) | Out-Null

        $lbl = New-Object System.Windows.Controls.TextBlock
        $lbl.Text = $def.Label
        $lbl.FontSize = 14
        $lbl.Foreground = New-Brush "#DBE3F0"
        $lbl.VerticalAlignment = "Center"
        $namePanel.Children.Add($lbl) | Out-Null

        if ($def.Type -eq "key") {
            $keyTag = New-Object System.Windows.Controls.Border
            $keyTag.CornerRadius = [System.Windows.CornerRadius]::new(4)
            $keyTag.Background = New-Brush "#1D2737"
            $keyTag.Padding = [System.Windows.Thickness]::new(6, 1, 6, 1)
            $keyTag.Margin = [System.Windows.Thickness]::new(8, 0, 0, 0)
            $keyTag.VerticalAlignment = "Center"
            $keyTagTxt = New-Object System.Windows.Controls.TextBlock
            $keyTagTxt.Text = "按键"; $keyTagTxt.FontSize = 10.5
            $keyTagTxt.Foreground = New-Brush "#7F90AA"
            $keyTag.Child = $keyTagTxt
            $namePanel.Children.Add($keyTag) | Out-Null
        }
        [System.Windows.Controls.Grid]::SetColumn($namePanel, 0)
        $row.Children.Add($namePanel) | Out-Null

        $coord = New-Object System.Windows.Controls.TextBlock
        $coord.FontFamily = New-Object System.Windows.Media.FontFamily("Cascadia Mono, Consolas")
        $coord.FontSize = 12.5
        $coord.VerticalAlignment = "Center"
        if ($def.Type -eq "key") {
            $coord.Text = "--"
            $coord.Foreground = New-Brush "#59667C"
        } else {
            $p = $sd.Points[$def.Id]
            if ($p) {
                $coord.Text = "($($p.X), $($p.Y))"
                $coord.Foreground = New-Brush "#A9B7CD"
            } else {
                $coord.Text = "[未配置]"
                $coord.Foreground = New-Brush "#E57373"
            }
        }
        [System.Windows.Controls.Grid]::SetColumn($coord, 1)
        $row.Children.Add($coord) | Out-Null

        if ($def.Type -eq "click" -and $sd.Points.Contains($def.Id)) {
            $pt = $sd.Points[$def.Id]
            $tagVal = "$($scheme.Id)|$($def.Id)"
            $noRange = [bool]$def.NoRange
            $btnRx = New-Object System.Windows.Controls.Button
            $btnRx.Style = $m.FindResource("BadgeButton")
            $btnRx.Tag = $tagVal
            $btnRx.HorizontalAlignment = "Left"
            $btnRx.VerticalAlignment = "Center"
            if ($noRange) {
                $btnRx.Content = "精准"
                $btnRx.IsEnabled = $false
                $btnRx.Opacity = 0.6
                $btnRx.ToolTip = "此步骤点击区域很小，固定使用精准坐标，不使用范围模式"
            } else {
                $btnRx.Content = "±$($pt.RangeX)"
                if ([int]$pt.RangeX -gt 0) { $btnRx.Background = New-Brush "#3A2F1F"; $btnRx.Foreground = New-Brush "#F5C06B" }
                $btnRx.ToolTip = "点击调整这一步的点击随机范围"
                $btnRx.Add_Click({
                    param($s, $e)
                    $parts = ([string]$s.Tag) -split '\|'
                    if ($parts.Count -lt 2) { return }
                    $sp = $script:Config.Schemes[$parts[0]].Points[$parts[1]]
                    if (-not $sp) { return }
                    $r = Show-RangeOverlay
                    if ($r) {
                        $sp.X = $r.X; $sp.Y = $r.Y; $sp.RangeX = $r.RangeX; $sp.RangeY = $r.RangeY
                        Read-UI
                        Save-Config
                        Refresh-UI
                        Set-UiDirty $false
                    }
                })
            }
            [System.Windows.Controls.Grid]::SetColumn($btnRx, 2)
            $row.Children.Add($btnRx) | Out-Null

            $btnRy = New-Object System.Windows.Controls.Button
            $btnRy.Style = $m.FindResource("BadgeButton")
            $btnRy.Tag = $tagVal
            $btnRy.HorizontalAlignment = "Left"
            $btnRy.VerticalAlignment = "Center"
            if ($noRange) {
                $btnRy.Content = "—"
                $btnRy.IsEnabled = $false
                $btnRy.Opacity = 0.6
                $btnRy.ToolTip = "此步骤点击区域很小，固定使用精准坐标，不使用范围模式"
            } else {
                $btnRy.Content = "±$($pt.RangeY)"
                if ([int]$pt.RangeY -gt 0) { $btnRy.Background = New-Brush "#3A2F1F"; $btnRy.Foreground = New-Brush "#F5C06B" }
                $btnRy.ToolTip = "点击调整这一步的点击随机范围"
                $btnRy.Add_Click({
                    param($s, $e)
                    $parts = ([string]$s.Tag) -split '\|'
                    if ($parts.Count -lt 2) { return }
                    $sp = $script:Config.Schemes[$parts[0]].Points[$parts[1]]
                    if (-not $sp) { return }
                    $r = Show-RangeOverlay
                    if ($r) {
                        $sp.X = $r.X; $sp.Y = $r.Y; $sp.RangeX = $r.RangeX; $sp.RangeY = $r.RangeY
                        Read-UI
                        Save-Config
                        Refresh-UI
                        Set-UiDirty $false
                    }
                })
            }
            [System.Windows.Controls.Grid]::SetColumn($btnRy, 3)
            $row.Children.Add($btnRy) | Out-Null
        }

        if ($def.HasDelay) {
            $d = $sd.Delays[$def.Id]
            $spDelay = New-Object System.Windows.Controls.StackPanel
            $spDelay.Orientation = "Horizontal"
            $spDelay.VerticalAlignment = "Center"

            $tbMin = New-Object System.Windows.Controls.TextBox
            $tbMin.Width = 60; $tbMin.Text = [string]$d.Min
            $tbMin.Tag = "$($scheme.Id)|$($def.Id)|Min"; $tbMin.Style = $m.FindResource("NumberBox")
            $tbMin.Add_TextChanged({ if (-not $script:SuppressDirty) { Set-UiDirty $true } })

            $tilde = New-Object System.Windows.Controls.TextBlock
            $tilde.Text = "~"; $tilde.Foreground = New-Brush "#6F7C92"
            $tilde.Margin = "8,0,8,0"; $tilde.VerticalAlignment = "Center"; $tilde.FontSize = 14

            $tbMax = New-Object System.Windows.Controls.TextBox
            $tbMax.Width = 60; $tbMax.Text = [string]$d.Max
            $tbMax.Tag = "$($scheme.Id)|$($def.Id)|Max"; $tbMax.Style = $m.FindResource("NumberBox")
            $tbMax.Add_TextChanged({ if (-not $script:SuppressDirty) { Set-UiDirty $true } })

            $dFloor = 0
            $dFk = "$($scheme.Id)|$($def.Id)"
            if ($script:DelayFloorMap.ContainsKey($dFk)) { $dFloor = [int]$script:DelayFloorMap[$dFk] }
            $dTip = "安全下限 ${dFloor}ms：低于这个值会自动抬高到 ${dFloor}ms，可自行改大"
            $tbMin.ToolTip = $dTip
            $tbMax.ToolTip = $dTip

            $spDelay.Children.Add($tbMin) | Out-Null
            $spDelay.Children.Add($tilde) | Out-Null
            $spDelay.Children.Add($tbMax) | Out-Null
            [System.Windows.Controls.Grid]::SetColumn($spDelay, 4)
            $row.Children.Add($spDelay) | Out-Null
        } elseif ($def.Repeat) {
            $lblFixed = New-Object System.Windows.Controls.TextBlock
            $lblFixed.Text = "固定 $($script:RepeatClickWaitMs)ms"
            $lblFixed.FontSize = 12
            $lblFixed.Foreground = New-Brush "#667389"
            $lblFixed.VerticalAlignment = "Center"
            $lblFixed.ToolTip = "重复点击间隔固定，不抖动、不开放调整（代码常量 RepeatClickWaitMs）"
            [System.Windows.Controls.Grid]::SetColumn($lblFixed, 4)
            $row.Children.Add($lblFixed) | Out-Null
        } else {
            $dash = New-Object System.Windows.Controls.TextBlock
            $dash.Text = "—"; $dash.Foreground = New-Brush "#4A5060"; $dash.VerticalAlignment = "Center"
            [System.Windows.Controls.Grid]::SetColumn($dash, 4)
            $row.Children.Add($dash) | Out-Null
        }

        if ($def.Repeat) {
            $spCount = New-Object System.Windows.Controls.StackPanel
            $spCount.Orientation = "Horizontal"
            $spCount.VerticalAlignment = "Center"

            $tbCount = New-Object System.Windows.Controls.TextBox
            $tbCount.Width = 40; $tbCount.Text = [string]$sd.Repeats[$def.Id]
            $tbCount.Tag = "$($scheme.Id)|$($def.Id)|Repeat"; $tbCount.Style = $m.FindResource("NumberBox")
            $tbCount.ToolTip = "重复点击次数（$($script:RepeatMin)~$($script:RepeatMax)，0 = 跳过）"
            $tbCount.Add_TextChanged({ if (-not $script:SuppressDirty) { Set-UiDirty $true } })

            $lblCi = New-Object System.Windows.Controls.TextBlock
            $lblCi.Text = "次"; $lblCi.Foreground = New-Brush "#8490A5"; $lblCi.FontSize = 12
            $lblCi.VerticalAlignment = "Center"; $lblCi.Margin = "5,0,0,0"

            $spCount.Children.Add($tbCount) | Out-Null
            $spCount.Children.Add($lblCi) | Out-Null
            [System.Windows.Controls.Grid]::SetColumn($spCount, 5)
            $row.Children.Add($spCount) | Out-Null
        }

        $rowBorder = New-Object System.Windows.Controls.Border
        $rowBorder.BorderBrush = New-Brush "#212A37"
        $rowBorder.BorderThickness = [System.Windows.Thickness]::new(0, 0, 0, 1)
        $rowBorder.Background = [System.Windows.Media.Brushes]::Transparent
        $rowBorder.Child = $row
        $rowBorder.Add_MouseEnter({ $this.Background = New-Brush "#1B2330" })
        $rowBorder.Add_MouseLeave({ $this.Background = [System.Windows.Media.Brushes]::Transparent })
        $list.Children.Add($rowBorder) | Out-Null
    }

    $clickTotal = 0; $missing = 0
    foreach ($def in $scheme.Steps) {
        if ($def.Type -eq "click") {
            $clickTotal++
            if (-not $sd.Points.Contains($def.Id)) { $missing++ }
        }
    }
    $emptyCard = $m.FindName("EmptyStateCard")
    $tableBorder = $m.FindName("TableBorder")
    $hdrPickup = $m.FindName("BtnPickup")
    if ($emptyCard -and $tableBorder) {
        if ($missing -gt 0) {
            $emptyCard.Visibility = "Visible"
            $tableBorder.Visibility = "Collapsed"
            if ($hdrPickup) { $hdrPickup.Visibility = "Collapsed" }
            $rangeTip = $m.FindName("RangeDelayTip")
            if ($rangeTip) { $rangeTip.Visibility = "Collapsed" }
            $titleTxt = $m.FindName("TxtEmptyTitle")
            if ($titleTxt) { $titleTxt.Text = "先把「$($scheme.Name)」的坐标配好" }
            $subTxt = $m.FindName("TxtEmptySub")
            if ($subTxt) { $subTxt.Text = "当前还差 $missing 个点击坐标（共 $clickTotal 个），配齐后自动生成步骤表。" }
            $emptyBtn = $m.FindName("BtnEmptyPickup")
            if ($emptyBtn) { $emptyBtn.Content = "开始配置坐标 · 还差 $missing 个" }
        } else {
            $emptyCard.Visibility = "Collapsed"
            $tableBorder.Visibility = "Visible"
            if ($hdrPickup) { $hdrPickup.Visibility = "Visible" }
        }
    }
    Update-SchemeCapsules
    Update-StartButton
    $script:SuppressDirty = $false
    Update-DirtyIndicator
}

function Read-UI {
    $m = $script:MainWindow
    $script:ReadUiAdjusted = $false
    $script:ReadUiAdjustMsg = ""
    $script:Config.Settings.ShowHintOnHide = [bool]$m.FindName("ChkShowHint").IsChecked

    if     ($m.FindName("RbTopRight").IsChecked)    { $script:Config.Settings.StatusPos = "TopRight" }
    elseif ($m.FindName("RbTopLeft").IsChecked)     { $script:Config.Settings.StatusPos = "TopLeft" }
    elseif ($m.FindName("RbBottomRight").IsChecked) { $script:Config.Settings.StatusPos = "BottomRight" }
    elseif ($m.FindName("RbBottomLeft").IsChecked)  { $script:Config.Settings.StatusPos = "BottomLeft" }
    elseif ($m.FindName("RbCenter").IsChecked)      { $script:Config.Settings.StatusPos = "Center" }

    $list = $m.FindName("PointList")
    foreach ($rowBorder in $list.Children) {
        foreach ($tb in (Get-AllTextBoxes $rowBorder)) {
            if (-not $tb.Tag) { continue }
            $parts = ([string]$tb.Tag) -split '\|'
            if ($parts.Count -ne 3) { continue }
            $sid = $parts[0]; $stid = $parts[1]; $typ = $parts[2]
            $sd = $script:Config.Schemes[$sid]
            if ($null -eq $sd) { continue }
            $stepLabel = $stid
            $fk = "$sid|$stid"
            if ($script:StepDefMap.ContainsKey($fk)) { $stepLabel = [string]$script:StepDefMap[$fk].Label }
            if ($typ -eq "Repeat") {
                if ($null -eq $sd.Repeats[$stid]) { continue }
                $val = 0
                if ([int]::TryParse($tb.Text, [ref]$val) -and $val -ge $script:RepeatMin -and $val -le $script:RepeatMax) {
                    $sd.Repeats[$stid] = [int]$val
                } else {
                    $tb.Text = [string]$sd.Repeats[$stid]
                    if (-not $script:ReadUiAdjusted) { $script:ReadUiAdjustMsg = "「$stepLabel」次数无效，已恢复为 $($sd.Repeats[$stid]) 次" }
                    $script:ReadUiAdjusted = $true
                }
            } else {
                if ($null -eq $sd.Delays[$stid]) { continue }
                $floor = 0
                if ($script:DelayFloorMap.ContainsKey($fk)) { $floor = [int]$script:DelayFloorMap[$fk] }
                $val = 0
                if ([int]::TryParse($tb.Text, [ref]$val) -and $val -le $script:MaxDelayMs) {
                    if ($val -lt $floor) {
                        $val = $floor
                        $tb.Text = [string]$val
                        if (-not $script:ReadUiAdjusted) { $script:ReadUiAdjustMsg = "「$stepLabel」延迟不能低于 ${floor}ms，已调回 ${floor}ms" }
                        $script:ReadUiAdjusted = $true
                    }
                    if ($typ -eq "Min") { $sd.Delays[$stid].Min = [int]$val }
                    else                { $sd.Delays[$stid].Max = [int]$val }
                } else {
                    if ($typ -eq "Min") { $tb.Text = [string]$sd.Delays[$stid].Min }
                    else                { $tb.Text = [string]$sd.Delays[$stid].Max }
                    if (-not $script:ReadUiAdjusted) { $script:ReadUiAdjustMsg = "「$stepLabel」延迟输入无效，已恢复原值" }
                    $script:ReadUiAdjusted = $true
                }
            }
        }
    }
    foreach ($sch in $script:SchemeDefs) {
        $sd = $script:Config.Schemes[$sch.Id]
        foreach ($st in $sch.Steps) {
            if ($st.HasDelay) {
                $d = $sd.Delays[$st.Id]
                if ($d.Max -lt $d.Min) {
                    $d.Max = $d.Min
                    if (-not $script:ReadUiAdjusted) { $script:ReadUiAdjustMsg = "延迟范围结束值不能小于起始值，已自动对齐" }
                    $script:ReadUiAdjusted = $true
                }
            }
        }
    }
}

function Initialize-SchemeTabs {
    $panel = $script:MainWindow.FindName("SchemeTabs")
    $panel.Children.Clear()
    $script:SchemeTabs = @{}
    $script:UiBusy = $true
    foreach ($sch in $script:SchemeDefs) {
        $rb = New-Object System.Windows.Controls.RadioButton
        $rb.Content = $sch.Name
        $rb.GroupName = "MainTab"
        $rb.Style = $script:MainWindow.FindResource("TabRadio")
        $rb.Tag = $sch.Id
        if ($sch.Id -eq $script:EditingScheme) { $rb.IsChecked = $true }
        $panel.Children.Add($rb) | Out-Null
        $script:SchemeTabs[$sch.Id] = $rb
    }
    $script:UiBusy = $false
    foreach ($sch in $script:SchemeDefs) {
        $rb = $script:SchemeTabs[$sch.Id]
        $rb.Add_Checked({
            param($s, $e)
            if ($script:UiBusy) { return }
            $id = [string]$s.Tag
            if ($script:State -eq "Running") {
                Show-Toast "执行中，无法切换方案"
                $script:UiBusy = $true
                if ($script:SchemeTabs[$script:EditingScheme]) { $script:SchemeTabs[$script:EditingScheme].IsChecked = $true }
                $script:UiBusy = $false
                return
            }
            if ($script:EditingScheme -ne $id) {
                Read-UI
                $script:EditingScheme = $id
                $script:ActiveSchemeId = $id
                $script:Config.ActiveScheme = $id
                Refresh-UI
                Save-Config
                Set-UiDirty $false
            }
            Show-Panel "Flow"
        })
    }
}

Initialize-SchemeTabs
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
$script:HK_ESC    = 5

function Invoke-ToggleHotkey {
    $now = $script:Clock.Elapsed.TotalMilliseconds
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
    foreach ($id in @($script:HK_TOGGLE, $script:HK_SELL, $script:HK_STOP, $script:HK_SHOW, $script:HK_ESC)) {
        [Native]::UnregisterHotKey($script:Hwnd, $id) | Out-Null
    }
    if ($UnregisterOnly) { return }

    $showVk = [int]$script:Config.Hotkeys.Show.Vk
    $showMod = [int]$script:Config.Hotkeys.Show.Mod
    if ($showVk -ge 1) {
        [Native]::RegisterHotKey($script:Hwnd, $script:HK_SHOW, [uint32]$showMod, [uint32]$showVk) | Out-Null
    }

    # 售卖/停止热键：小窗可见，或正在售卖（Running）时保持注册；收起小窗不再让停止键失效
    if ($script:StatusWindow -and ($script:StatusWindow.IsVisible -or $script:State -eq "Running")) {
        $sellVk = [int]$script:Config.Hotkeys.Sell.Vk
        $stopVk = [int]$script:Config.Hotkeys.Stop.Vk
        $sellMod = [int]$script:Config.Hotkeys.Sell.Mod
        $stopMod = [int]$script:Config.Hotkeys.Stop.Mod
        $hasSell = $sellVk -ge 1
        $hasStop = $stopVk -ge 1
        if ($hasSell -and $hasStop -and $sellVk -eq $stopVk -and $sellMod -eq $stopMod) {
            [Native]::RegisterHotKey($script:Hwnd, $script:HK_TOGGLE, [uint32]$sellMod, [uint32]$sellVk) | Out-Null
        } else {
            if ($hasSell) { [Native]::RegisterHotKey($script:Hwnd, $script:HK_SELL, [uint32]$sellMod, [uint32]$sellVk) | Out-Null }
            if ($hasStop) { [Native]::RegisterHotKey($script:Hwnd, $script:HK_STOP, [uint32]$stopMod, [uint32]$stopVk) | Out-Null }
        }
    }

    # ESC 急停：仅在售卖 Running 期间注册，结束立刻注销，平时绝不占用游戏 ESC
    if ($script:State -eq "Running") {
        [Native]::RegisterHotKey($script:Hwnd, $script:HK_ESC, 0, 0x1B) | Out-Null
    }
}

function Set-HotkeyBinding([string]$which, [int]$vk, [int]$mod = 0) {
    $labelMap = @{ Sell = "BtnSellKey"; Stop = "BtnStopKey"; Show = "BtnShowKey" }
    $bindMap = @{ Sell = "BtnSellBind"; Stop = "BtnStopBind"; Show = "BtnShowBind" }
    $name = if ($vk -ge 1) { Get-HotkeyDisplayName $vk $mod } else { "未绑定" }
    $script:Config.Hotkeys[$which] = @{ Vk = $vk; Mod = $mod; Name = $name }
    if ($script:MainWindow) {
        $lbl = $script:MainWindow.FindName($labelMap[$which])
        if ($lbl) {
            $lbl.Content = $name
            if ($which -ne "Show") {
                $lbl.Foreground = New-Brush $(if ($vk -ge 1) { "#E4E7EC" } else { "#F0C76A" })
            }
        }
        $bindBtn = $script:MainWindow.FindName($bindMap[$which])
        if ($bindBtn) { $bindBtn.Content = if ($vk -ge 1) { "重新绑定" } else { "绑定按键" } }
    }
    Register-AllHotkeys
    Save-Config
}

function Bind-Hotkey([string]$which) {
    $map = @{ Sell = "BtnSellBind"; Stop = "BtnStopBind"; Show = "BtnShowBind" }
    $btn = $script:MainWindow.FindName($map[$which])
    $orig = $btn.Content; $btn.Content = "请按键..."; $btn.IsEnabled = $false
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([action] {}, [System.Windows.Threading.DispatcherPriority]::Render)
    $r = Wait-ForKeyPress 5000
    $btn.Content = $orig; $btn.IsEnabled = $true
    if ($r.Vk -ne 0) { Set-HotkeyBinding $which $r.Vk $r.Mod }
}

function Update-HotkeySetupDialog($dlg) {
    if (-not $dlg) { return }
    $sellVk = [int]$script:Config.Hotkeys.Sell.Vk
    $stopVk = [int]$script:Config.Hotkeys.Stop.Vk
    $sellName = if ($sellVk -ge 1) { [string]$script:Config.Hotkeys.Sell.Name } else { "未绑定" }
    $stopName = if ($stopVk -ge 1) { [string]$script:Config.Hotkeys.Stop.Name } else { "未绑定" }

    $ts = $dlg.FindName("TxtSetupSellKey")
    if ($ts) {
        $ts.Text = $sellName
        $ts.Foreground = New-Brush $(if ($sellVk -ge 1) { "#DCE6F5" } else { "#F0C76A" })
    }
    $tt = $dlg.FindName("TxtSetupStopKey")
    if ($tt) {
        $tt.Text = $stopName
        $tt.Foreground = New-Brush $(if ($stopVk -ge 1) { "#DCE6F5" } else { "#F0C76A" })
    }
    $bs = $dlg.FindName("BtnSetupSell")
    if ($bs) { $bs.Content = if ($sellVk -ge 1) { "重新绑定" } else { "绑定按键" } }
    $bt = $dlg.FindName("BtnSetupStop")
    if ($bt) { $bt.Content = if ($stopVk -ge 1) { "重新绑定" } else { "绑定按键" } }

    $start = $dlg.FindName("BtnSetupStart")
    if ($start) { $start.IsEnabled = ($sellVk -ge 1 -and $stopVk -ge 1) }
}

function Start-SetupHotkeyBind([string]$which) {
    $dlg = $script:HotkeySetupDialog
    if (-not $dlg) { return }
    $btnName = if ($which -eq "Sell") { "BtnSetupSell" } else { "BtnSetupStop" }
    $btn = $dlg.FindName($btnName)
    if (-not $btn) { return }
    $btn.Content = "请按键..."; $btn.IsEnabled = $false
    $start = $dlg.FindName("BtnSetupStart")
    if ($start) { $start.IsEnabled = $false }
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([action] {}, [System.Windows.Threading.DispatcherPriority]::Render)
    $r = Wait-ForKeyPress 5000
    $btn.IsEnabled = $true
    if ($r.Vk -ge 1) { Set-HotkeyBinding $which $r.Vk $r.Mod }
    Update-HotkeySetupDialog $dlg
}

function Show-HotkeySetupDialog {
    $dlg = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$xamlHotkeySetup)))
    $dlg.Owner = $script:MainWindow
    $script:HotkeySetupDialog = $dlg
    $script:HotkeySetupAccepted = $false
    $dlg.FindName("BtnSetupSell").Add_Click({ Start-SetupHotkeyBind "Sell" })
    $dlg.FindName("BtnSetupStop").Add_Click({ Start-SetupHotkeyBind "Stop" })
    $dlg.FindName("BtnSetupCancel").Add_Click({ $script:HotkeySetupDialog.Close() })
    $dlg.FindName("BtnSetupStart").Add_Click({
        $script:HotkeySetupAccepted = $true
        $script:HotkeySetupDialog.Close()
    })
    $dlg.Add_KeyDown({
        param($s, $e)
        if ($e.Key -eq [System.Windows.Input.Key]::Escape) {
            $e.Handled = $true
            $script:HotkeySetupDialog.Close()
        }
    })
    Update-HotkeySetupDialog $dlg
    $dlg.ShowDialog() | Out-Null
    $script:HotkeySetupDialog = $null
    return [bool]$script:HotkeySetupAccepted
}

$script:MainWindow.FindName("BtnSellBind").Add_Click({ Bind-Hotkey "Sell" })
$script:MainWindow.FindName("BtnStopBind").Add_Click({ Bind-Hotkey "Stop" })
$script:MainWindow.FindName("BtnShowBind").Add_Click({ Bind-Hotkey "Show" })

$script:MainWindow.FindName("BtnSave").Add_Click({
    Read-UI
    Save-Config
    $adj = $script:ReadUiAdjusted
    $msg = $script:ReadUiAdjustMsg
    $rangeTip = $script:MainWindow.FindName("RangeDelayTip")
    if ($rangeTip) { $rangeTip.Visibility = "Collapsed" }
    Refresh-UI
    Set-UiDirty $false
    if ($adj) {
        if ([string]::IsNullOrWhiteSpace($msg)) { $msg = "无效或过低的延迟已自动修正" }
        Show-Toast $msg -DurationMs 2400
    } else {
        Show-Toast "配置已保存"
    }
})

$script:MainWindow.FindName("BtnStart").Add_Click({
    if ($script:State -eq "Running") { Stop-SellSequence; return }
    Read-UI
    $adj = $script:ReadUiAdjusted
    $msg = $script:ReadUiAdjustMsg
    Save-Config
    Set-UiDirty $false
    $scheme = Get-SchemeDef $script:ActiveSchemeId
    $missing = 0
    foreach ($d in $scheme.Steps) {
        if ($d.Type -eq "click" -and -not $script:Config.Schemes[$scheme.Id].Points.Contains($d.Id)) { $missing++ }
    }
    if ($missing -gt 0) { Show-Toast "【$($scheme.Name)】还有 $missing 个坐标未配置"; return }
    $sellVk = [int]$script:Config.Hotkeys.Sell.Vk
    $stopVk = [int]$script:Config.Hotkeys.Stop.Vk
    if ($sellVk -lt 1 -or $stopVk -lt 1) {
        if (-not (Show-HotkeySetupDialog)) { return }
        $sellVk = [int]$script:Config.Hotkeys.Sell.Vk
        $stopVk = [int]$script:Config.Hotkeys.Stop.Vk
        if ($sellVk -lt 1 -or $stopVk -lt 1) { return }
    }
    $rangeTip = $script:MainWindow.FindName("RangeDelayTip")
    if ($rangeTip) { $rangeTip.Visibility = "Collapsed" }
    if ($adj) {
        if ([string]::IsNullOrWhiteSpace($msg)) { $msg = "无效或过低的延迟已自动修正" }
        Show-Toast $msg -DurationMs 2200
    }
    $script:MainWindow.Hide()
    Show-StatusWindow
    if (-not $script:WindowHotkeyHintShown) {
        $script:WindowHotkeyHintShown = $true
        if ($script:Config.Settings.ShowHintOnHide) {
            Show-Toast "小窗显示时，售卖键才会触发（防误触）" -DurationMs 2600
        }
    }
})

$script:MainWindow.FindName("BtnPickup").Add_Click({ Open-PickupFlow })
$script:MainWindow.FindName("BtnEmptyPickup").Add_Click({ Open-PickupFlow })

$script:StatusWindow.FindName("BtnCfg").Add_Click({
    $script:StatusWindow.Hide()
    if (-not $script:MainWindow.IsVisible) { Refresh-UI }
    $script:MainWindow.Show()
    $script:MainWindow.Activate()
})
$script:StatusWindow.FindName("BtnMin").Add_Click({ Hide-StatusWindow })
$script:StatusWindow.Add_MouseRightButtonUp({
    $menu = New-Object System.Windows.Controls.ContextMenu
    $m1 = New-Object System.Windows.Controls.MenuItem; $m1.Header = "打开主界面"
    $m1.Add_Click({ $script:StatusWindow.Hide(); if (-not $script:MainWindow.IsVisible) { Refresh-UI }; $script:MainWindow.Show(); $script:MainWindow.Activate() })
    $menu.Items.Add($m1) | Out-Null
    $m2 = New-Object System.Windows.Controls.MenuItem; $m2.Header = "收起小窗"
    $m2.Add_Click({ Hide-StatusWindow })
    $menu.Items.Add($m2) | Out-Null
    $menu.IsOpen = $true
})
#endregion

#region ---------- 13. 托盘 ----------
function New-LinTrayIconData {
    # 优先加载与主界面一致的品牌图标；缺失时退回内置绘制图标
    $icoPath = Join-Path $script:ScriptDir "assets\logo.ico"
    if (Test-Path -LiteralPath $icoPath) {
        try {
            $fileIcon = [System.Drawing.Icon]::new($icoPath)
            $fileBmp = $fileIcon.ToBitmap()
            return @{ Bitmap = $fileBmp; Icon = $fileIcon; HIcon = [IntPtr]::Zero }
        } catch {}
    }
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
$script:NotifyIcon.Text = "麟枢 · 三角洲交易行上架助手"
$script:NotifyIcon.Visible = $true

$script:NotifyIcon.Add_MouseClick({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $script:StatusWindow.Dispatcher.Invoke([Action] { Show-StatusWindow })
    }
})

$contextMenu = New-Object System.Windows.Forms.ContextMenuStrip
$menuItemConfig = New-Object System.Windows.Forms.ToolStripMenuItem("打开主界面")
$menuItemConfig.Add_Click({
    $script:MainWindow.Dispatcher.Invoke([Action] {
        $script:StatusWindow.Hide()
        if (-not $script:MainWindow.IsVisible) { Refresh-UI }
        $script:MainWindow.Show(); $script:MainWindow.Activate()
    })
})
$menuItemShowStatus = New-Object System.Windows.Forms.ToolStripMenuItem("显示小窗")
$menuItemShowStatus.Add_Click({ $script:StatusWindow.Dispatcher.Invoke([Action] { Show-StatusWindow }) })
$menuItemExit = New-Object System.Windows.Forms.ToolStripMenuItem("完全退出")
$menuItemExit.Add_Click({ $script:MainWindow.Dispatcher.Invoke([Action] { Request-AppExit }) })

$contextMenu.Items.Add($menuItemConfig) | Out-Null
$contextMenu.Items.Add($menuItemShowStatus) | Out-Null
$contextMenu.Items.Add($menuItemExit) | Out-Null
$script:NotifyIcon.ContextMenuStrip = $contextMenu

function Show-StatusWindow {
    if (-not $script:StatusWindow.IsVisible) {
        $screenW = [System.Windows.SystemParameters]::PrimaryScreenWidth
        $screenH = [System.Windows.SystemParameters]::PrimaryScreenHeight
        $sw = [double]$script:StatusWindow.Width
        $sh = [double]$script:StatusWindow.Height
        $mg = 24
        switch ($script:Config.Settings.StatusPos) {
            "TopLeft"     { $script:StatusWindow.Left = $mg;            $script:StatusWindow.Top = $mg }
            "TopRight"    { $script:StatusWindow.Left = $screenW - $sw - $mg; $script:StatusWindow.Top = $mg }
            "BottomLeft"  { $script:StatusWindow.Left = $mg;            $script:StatusWindow.Top = $screenH - $sh - $mg }
            "BottomRight" { $script:StatusWindow.Left = $screenW - $sw - $mg; $script:StatusWindow.Top = $screenH - $sh - $mg }
            "Center"      { $script:StatusWindow.Left = ($screenW - $sw) / 2; $script:StatusWindow.Top = ($screenH - $sh) / 2 }
            default       { $script:StatusWindow.Left = $screenW - $sw - $mg; $script:StatusWindow.Top = $mg }
        }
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

function Hide-StatusWindow {
    $script:StatusWindow.Hide()
    if ($script:Config.Settings.ShowHintOnHide) {
        if ($script:State -eq "Running") {
            Show-Toast "售卖仍在进行，按 $($script:Config.Hotkeys.Stop.Name) 可随时终止" -DurationMs 2200
        } else {
            Show-Toast "再次按 $($script:Config.Hotkeys.Show.Name) 唤出" -DurationMs 2000
        }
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
                $script:HK_ESC    { if ($script:State -eq "Running") { Stop-SellSequence } }
                $script:HK_SHOW   { if ($script:StatusWindow.IsVisible) { Hide-StatusWindow } else { Show-StatusWindow } }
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
    Release-AllHeldInput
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