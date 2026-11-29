Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$winApi = Add-Type -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)]
public struct POINT { public int x; public int y; }

[StructLayout(LayoutKind.Sequential)]
public struct SIZE { public int cx; public int cy; }

[StructLayout(LayoutKind.Sequential)]
public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }

[StructLayout(LayoutKind.Sequential, Pack = 1)]
public struct BLENDFUNCTION {
    public byte BlendOp;
    public byte BlendFlags;
    public byte SourceConstantAlpha;
    public byte AlphaFormat;
}

public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

[DllImport("user32.dll")]
public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

[DllImport("user32.dll")]
public static extern bool IsWindowVisible(IntPtr hWnd);

[DllImport("user32.dll")]
public static extern int GetWindowLong(IntPtr hWnd, int nIndex);

[DllImport("user32.dll")]
public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);

[DllImport("dwmapi.dll")]
public static extern int DwmGetWindowAttribute(IntPtr hwnd, int dwAttribute, out RECT pvAttribute, int cbAttribute);

[DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
public static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize, IntPtr hdcSrc, ref POINT pprSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);

[DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
public static extern IntPtr GetDC(IntPtr hWnd);

[DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
public static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);

[DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
public static extern IntPtr CreateCompatibleDC(IntPtr hDC);

[DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
public static extern bool DeleteDC(IntPtr hdc);

[DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
public static extern IntPtr SelectObject(IntPtr hDC, IntPtr hObject);

[DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
public static extern bool DeleteObject(IntPtr hObject);

[DllImport("psapi.dll")]
public static extern bool EmptyWorkingSet(IntPtr hProcess);

[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
public class MEMORYSTATUSEX {
    public uint dwLength;
    public uint dwMemoryLoad;
    public ulong ullTotalPhys;
    public ulong ullAvailPhys;
    public ulong ullTotalPageFile;
    public ulong ullAvailPageFile;
    public ulong ullTotalVirtual;
    public ulong ullAvailVirtual;
    public ulong ullAvailExtendedVirtual;
    public MEMORYSTATUSEX() { this.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX)); }
}

[DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
[return: MarshalAs(UnmanagedType.Bool)]
public static extern bool GlobalMemoryStatusEx([In, Out] MEMORYSTATUSEX lpBuffer);
'@ -Name 'Native' -Namespace 'Win32' -PassThru

$script:expanded = $false
$script:showCpu  = $false
$script:showNet  = $true
$script:textOnly = $false
$script:bgAlpha  = 215
$script:statusMsg = $null
$script:memStat  = New-Object Win32.Native+MEMORYSTATUSEX

# Auto-Trim Configuration & Cooldown State
$script:autoTrimThreshold = 0       # 0 = Off, 85 = >=85%, 90 = >=90%
$script:autoTrimIntervalMins = 0    # 0 = Off, else 5, 15, 30, 60 mins
$script:lastHighTrimTime = [DateTime]::MinValue
$script:lastPeriodicTrimTime = [DateTime]::UtcNow

# Network counter state
$script:lastRx = 0
$script:lastTx = 0
$script:lastNetTime = [DateTime]::UtcNow
$script:pingObj = New-Object System.Net.NetworkInformation.Ping

function Invoke-RamTrim([string]$reason) {
    [Win32.Native]::GlobalMemoryStatusEx($script:memStat) | Out-Null
    $before = $script:memStat.ullAvailPhys
    foreach ($p in [System.Diagnostics.Process]::GetProcesses()) {
        try { [Win32.Native]::EmptyWorkingSet($p.Handle) | Out-Null } catch {}
    }
    Start-Sleep -Milliseconds 150
    [Win32.Native]::GlobalMemoryStatusEx($script:memStat) | Out-Null
    $after = $script:memStat.ullAvailPhys
    $freedMB = [math]::Max(0, [math]::Round(($after - $before) / 1MB, 0))
    $script:statusMsg = "[*] $reason Freed ~$freedMB MB"
}

function Get-NetStats {
    $rx = 0; $tx = 0
    foreach ($nic in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($nic.OperationalStatus -eq 'Up' -and $nic.NetworkInterfaceType -ne 'Loopback') {
            $stats = $nic.GetIPv4Statistics()
            $rx += $stats.BytesReceived
            $tx += $stats.BytesSent
        }
    }
    $now = [DateTime]::UtcNow
    $sec = ($now - $script:lastNetTime).TotalSeconds
    if ($script:lastRx -eq 0 -or $sec -le 0) {
        $script:lastRx = $rx; $script:lastTx = $tx; $script:lastNetTime = $now
        return @{ Down = "0 KB/s"; Up = "0 KB/s" }
    }
    $dRate = ($rx - $script:lastRx) / $sec
    $uRate = ($tx - $script:lastTx) / $sec
    $script:lastRx = $rx; $script:lastTx = $tx; $script:lastNetTime = $now

    $dStr = if ($dRate -ge 1MB) { "{0:N1} MB/s" -f ($dRate / 1MB) } else { "{0:N0} KB/s" -f ($dRate / 1KB) }
    $uStr = if ($uRate -ge 1MB) { "{0:N1} MB/s" -f ($uRate / 1MB) } else { "{0:N0} KB/s" -f ($uRate / 1KB) }
    return @{ Down = $dStr; Up = $uStr }
}

function Get-CooperativeVerticalPosition([IntPtr]$selfHandle, [int]$w, [int]$h) {
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $obstacles = New-Object System.Collections.Generic.List[Drawing.Rectangle]

    $callback = [Win32.Native+EnumWindowsProc]{
        param($hwnd, $lparam)
        if ($hwnd -ne $selfHandle -and [Win32.Native]::IsWindowVisible($hwnd)) {
            $exStyle = [Win32.Native]::GetWindowLong($hwnd, -20)
            if (($exStyle -band 0x00000008) -ne 0) {
                $r = New-Object Win32.Native+RECT
                $ok = ([Win32.Native]::DwmGetWindowAttribute($hwnd, 9, [ref]$r, [Runtime.InteropServices.Marshal]::SizeOf($r)) -eq 0)
                if (-not $ok) {
                    $ok = [Win32.Native]::GetWindowRect($hwnd, [ref]$r)
                }
                if ($ok) {
                    $ow = $r.Right - $r.Left
                    $oh = $r.Bottom - $r.Top
                    if ($ow -gt 10 -and $ow -lt ($area.Width * 0.8) -and $oh -gt 10 -and $oh -lt ($area.Height * 0.8)) {
                        $obstacles.Add((New-Object Drawing.Rectangle($r.Left, $r.Top, $ow, $oh)))
                    }
                }
            }
        }
        return $true
    }
    [Win32.Native]::EnumWindows($callback, [IntPtr]::Zero) | Out-Null

    $sortedObs = $obstacles | Sort-Object -Property Bottom -Descending
    $x = $area.Right - $w - 10
    $y = $area.Bottom - $h - 10
    $gap = 6

    $moved = $true
    $guard = 0
    while ($moved -and $guard -lt 25) {
        $moved = $false
        $guard++
        $candidate = New-Object Drawing.Rectangle($x, $y, $w, $h)
        foreach ($obs in $sortedObs) {
            if ($candidate.IntersectsWith($obs)) {
                $y = $obs.Top - $h - $gap
                $moved = $true
                break
            }
        }
    }

    if ($y -lt ($area.Top + 10)) {
        $y = $area.Bottom - $h - 10
        $x = $area.Right - ($w * 2) - 20
    }
    return (New-Object Drawing.Point($x, $y))
}

$formCode = @'
using System;
using System.Windows.Forms;
public class LayeredForm : Form {
    public LayeredForm() {
        this.FormBorderStyle = FormBorderStyle.None;
        this.ShowInTaskbar = false;
        this.TopMost = true;
    }
    protected override CreateParams CreateParams {
        get {
            CreateParams cp = base.CreateParams;
            cp.ExStyle |= 0x00080000;
            return cp;
        }
    }
}
'@
Add-Type -TypeDefinition $formCode -ReferencedAssemblies System.Windows.Forms

$form = New-Object LayeredForm
$form.Cursor = [Windows.Forms.Cursors]::Hand

$fontMainPill = New-Object Drawing.Font('Cascadia Mono', 9.0, [Drawing.FontStyle]::Regular)
$fontMainBold = New-Object Drawing.Font('Cascadia Mono', 9.5, [Drawing.FontStyle]::Bold)
$fontProc     = New-Object Drawing.Font('Cascadia Mono', 8.2, [Drawing.FontStyle]::Regular)
$fontProcBold = New-Object Drawing.Font('Cascadia Mono', 8.5, [Drawing.FontStyle]::Bold)

function New-RoundedRectPath([Drawing.Rectangle]$rect, [int]$radius) {
    $path = New-Object Drawing.Drawing2D.GraphicsPath
    $d = $radius * 2
    $path.AddArc($rect.X, $rect.Y, $d, $d, 180, 90)
    $path.AddArc($rect.Right - $d, $rect.Y, $d, $d, 270, 90)
    $path.AddArc($rect.Right - $d, $rect.Bottom - $d, $d, $d, 0, 90)
    $path.AddArc($rect.X, $rect.Bottom - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

function Get-ExpandedDetails {
    $ramMap = @{}
    $cpuMap = @{}
    foreach ($p in [System.Diagnostics.Process]::GetProcesses()) {
        $name = $p.ProcessName
        $ramMap[$name] += $p.WorkingSet64
        if ($script:showCpu) {
            try { $cpuMap[$name] += $p.TotalProcessorTime.TotalSeconds } catch {}
        }
    }

    $lines = @("-----------------------------------")
    $lines += "TOP RAM:"
    $topRam = $ramMap.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 3
    foreach ($item in $topRam) {
        $mb = [math]::Round($item.Value / 1MB, 0)
        $n = if ($item.Key.Length -gt 16) { $item.Key.Substring(0, 13) + '...' } else { $item.Key.PadRight(16) }
        $lines += " $n $mb MB"
    }

    if ($script:showCpu) {
        $lines += "TOP CPU (Total Secs):"
        $topCpu = $cpuMap.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 3
        foreach ($item in $topCpu) {
            $sec = [math]::Round($item.Value, 1)
            $n = if ($item.Key.Length -gt 16) { $item.Key.Substring(0, 13) + '...' } else { $item.Key.PadRight(16) }
            $lines += " $n ${sec}s"
        }
    }

    if ($script:showNet) {
        $lines += "NETWORK:"
        try {
            $reply = $script:pingObj.Send('8.8.8.8', 350)
            $pingStr = if ($reply.Status -eq 'Success') { "$($reply.RoundtripTime) ms" } else { "Timeout" }
        } catch { $pingStr = "Offline" }
        $ip = ([System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName()) | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | Select-Object -First 1).IPAddressToString
        $lines += " Ping (8.8.8.8)   $pingStr"
        $lines += " Local IPv4       $ip"
    }
    return ($lines -join "`n")
}

function Set-LayeredBitmap([Drawing.Bitmap]$bmp, [int]$x, [int]$y) {
    $screenDc = [Win32.Native]::GetDC([IntPtr]::Zero)
    $memDc = [Win32.Native]::CreateCompatibleDC($screenDc)
    $hBitmap = $bmp.GetHbitmap([Drawing.Color]::FromArgb(0))
    $oldBitmap = [Win32.Native]::SelectObject($memDc, $hBitmap)

    $size = New-Object Win32.Native+SIZE; $size.cx = $bmp.Width; $size.cy = $bmp.Height
    $pointSource = New-Object Win32.Native+POINT; $pointSource.x = 0; $pointSource.y = 0
    $topPos = New-Object Win32.Native+POINT; $topPos.x = $x; $topPos.y = $y

    $blend = New-Object Win32.Native+BLENDFUNCTION
    $blend.BlendOp = 0; $blend.BlendFlags = 0; $blend.SourceConstantAlpha = 255; $blend.AlphaFormat = 1

    [Win32.Native]::UpdateLayeredWindow($form.Handle, $screenDc, [ref]$topPos, [ref]$size, $memDc, [ref]$pointSource, 0, [ref]$blend, 2) | Out-Null

    [Win32.Native]::SelectObject($memDc, $oldBitmap) | Out-Null
    [Win32.Native]::DeleteObject($hBitmap) | Out-Null
    [Win32.Native]::DeleteDC($memDc) | Out-Null
    [Win32.Native]::ReleaseDC([IntPtr]::Zero, $screenDc) | Out-Null
}

$updateUI = {
    [Win32.Native]::GlobalMemoryStatusEx($script:memStat) | Out-Null
    $pct = $script:memStat.dwMemoryLoad
    $now = [DateTime]::UtcNow

    # Condition 1: Auto-Trim when RAM exceeds configured high-load threshold (with 60s cooldown)
    if ($script:autoTrimThreshold -gt 0 -and $pct -ge $script:autoTrimThreshold) {
        if (($now - $script:lastHighTrimTime).TotalSeconds -ge 60) {
            $script:lastHighTrimTime = $now
            $script:lastPeriodicTrimTime = $now
            Invoke-RamTrim "High-Load Trim!"
            [Win32.Native]::GlobalMemoryStatusEx($script:memStat) | Out-Null
            $pct = $script:memStat.dwMemoryLoad
        }
    }

    # Condition 2: Periodic Auto-Trim on configured interval
    if ($script:autoTrimIntervalMins -gt 0) {
        if (($now - $script:lastPeriodicTrimTime).TotalMinutes -ge $script:autoTrimIntervalMins) {
            $script:lastPeriodicTrimTime = $now
            Invoke-RamTrim "Auto-Trim!"
            [Win32.Native]::GlobalMemoryStatusEx($script:memStat) | Out-Null
            $pct = $script:memStat.dwMemoryLoad
        }
    }

    $tot  = [math]::Round($script:memStat.ullTotalPhys / 1GB, 1)
    $free = [math]::Round($script:memStat.ullAvailPhys / 1GB, 1)
    $used = [math]::Round($tot - $free, 1)

    if ($script:statusMsg) {
        $mainText = $script:statusMsg
        $script:statusMsg = $null
        $mainColor = [Drawing.Color]::FromArgb(255, 56, 189, 248)
    } else {
        if ($script:textOnly) {
            if ($pct -ge 85)     { $mainColor = [Drawing.Color]::FromArgb(255, 255, 42, 109) }
            elseif ($pct -ge 65) { $mainColor = [Drawing.Color]::FromArgb(255, 255, 183, 3) }
            else                 { $mainColor = [Drawing.Color]::FromArgb(255, 0, 240, 255) }
            $procColor = [Drawing.Color]::FromArgb(255, 248, 250, 252)
        } else {
            if ($pct -ge 85)     { $mainColor = [Drawing.Color]::FromArgb(255, 248, 113, 113) }
            elseif ($pct -ge 65) { $mainColor = [Drawing.Color]::FromArgb(255, 251, 191, 36) }
            else                 { $mainColor = [Drawing.Color]::FromArgb(255, 52, 211, 153) }
            $procColor = [Drawing.Color]::FromArgb(255, 228, 228, 231)
        }

        $arrow = if ($script:expanded) { 'v' } else { '^' }
        $parts = @("RAM $used/$tot GB ($free GB)")

        if ($script:showCpu) {
            $cpuLoad = [math]::Round((Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average, 0)
            $parts += "CPU $cpuLoad%"
        }
        if ($script:showNet) {
            $net = Get-NetStats
            $parts += "DL $($net.Down) | UL $($net.Up)"
        }
        $mainText = "[$arrow] " + ($parts -join " | ")
    }

    $procText = if ($script:expanded) { Get-ExpandedDetails } else { "" }

    $fMain = if ($script:textOnly) { $fontMainBold } else { $fontMainPill }
    $fProc = if ($script:textOnly) { $fontProcBold } else { $fontProc }

    $tmpBmp = New-Object Drawing.Bitmap(1, 1)
    $tmpG = [Drawing.Graphics]::FromImage($tmpBmp)
    $tmpG.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAlias
    $mainSize = $tmpG.MeasureString($mainText, $fMain)
    $w = [math]::Ceiling($mainSize.Width) + 20
    $h = [math]::Ceiling($mainSize.Height) + 12
    if ($script:expanded -and $procText) {
        $procSize = $tmpG.MeasureString($procText, $fProc)
        $w = [math]::Max($w, [math]::Ceiling($procSize.Width) + 20)
        $h += [math]::Ceiling($procSize.Height) + 4
    }
    $tmpG.Dispose()
    $tmpBmp.Dispose()

    $bmp = New-Object Drawing.Bitmap($w, $h, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAlias

    $rect = New-Object Drawing.Rectangle(0, 0, ($w - 1), ($h - 1))
    $path = New-RoundedRectPath $rect 8

    if ($script:textOnly) {
        $hitBrush = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(5, 0, 0, 0))
        $g.FillPath($hitBrush, $path)
        $shadowBrush = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(215, 10, 10, 15))
        foreach ($dx in @(-1, 0, 1)) {
            foreach ($dy in @(-1, 0, 1)) {
                if ($dx -ne 0 -or $dy -ne 0) {
                    $g.DrawString($mainText, $fMain, $shadowBrush, (10 + $dx), (6 + $dy))
                    if ($script:expanded -and $procText) {
                        $g.DrawString($procText, $fProc, $shadowBrush, (10 + $dx), (6 + $mainSize.Height + 2 + $dy))
                    }
                }
            }
        }
    } else {
        $bgBrush = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb($script:bgAlpha, 24, 24, 27))
        $g.FillPath($bgBrush, $path)
        $borderPen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(75, 255, 255, 255), 1)
        $g.DrawPath($borderPen, $path)
    }

    $brushMain = New-Object Drawing.SolidBrush($mainColor)
    $g.DrawString($mainText, $fMain, $brushMain, 10, 6)

    if ($script:expanded -and $procText) {
        $brushProc = New-Object Drawing.SolidBrush($procColor)
        $g.DrawString($procText, $fProc, $brushProc, 10, (6 + $mainSize.Height + 2))
    }
    $g.Dispose()

    $pos = Get-CooperativeVerticalPosition $form.Handle $w $h
    $form.Size = New-Object Drawing.Size($w, $h)
    $form.Location = $pos
    Set-LayeredBitmap $bmp $pos.X $pos.Y
    $bmp.Dispose()
}

$menu = New-Object Windows.Forms.ContextMenuStrip
$menu.BackColor = '#27272A'
$menu.ForeColor = 'White'

$trimItem = $menu.Items.Add('Trim Unused RAM Now')
$trimItem.Add_Click({
    Invoke-RamTrim "Trimmed!"
    & $updateUI
})

# Auto-Trim Submenu (High Load Threshold + Periodic Interval)
$autoTrimParent = New-Object Windows.Forms.ToolStripMenuItem('Auto-Trim RAM')

$threshHeader = New-Object Windows.Forms.ToolStripMenuItem('--- High-Load Trigger ---')
$threshHeader.Enabled = $false
$autoTrimParent.DropDownItems.Add($threshHeader) | Out-Null

$threshOptions = @(
    @{ Name = 'High-Load: Off'; Val = 0 },
    @{ Name = 'When RAM >= 85% (Recommended)'; Val = 85 },
    @{ Name = 'When RAM >= 90%'; Val = 90 }
)
$threshItems = @()
foreach ($opt in $threshOptions) {
    $ti = New-Object Windows.Forms.ToolStripMenuItem($opt.Name)
    $ti.Tag = $opt.Val
    if ($opt.Val -eq 0) { $ti.Checked = $true }
    $ti.Add_Click({
        $script:autoTrimThreshold = $this.Tag
        foreach ($item in $threshItems) { $item.Checked = ($item.Tag -eq $this.Tag) }
    })
    $threshItems += $ti
    $autoTrimParent.DropDownItems.Add($ti) | Out-Null
}

$autoTrimParent.DropDownItems.Add('-') | Out-Null

$intHeader = New-Object Windows.Forms.ToolStripMenuItem('--- Periodic Trigger ---')
$intHeader.Enabled = $false
$autoTrimParent.DropDownItems.Add($intHeader) | Out-Null

$intOptions = @(
    @{ Name = 'Periodic: Off'; Val = 0 },
    @{ Name = 'Every 5 Mins'; Val = 5 },
    @{ Name = 'Every 15 Mins'; Val = 15 },
    @{ Name = 'Every 30 Mins'; Val = 30 },
    @{ Name = 'Every 60 Mins'; Val = 60 }
)
$intItems = @()
foreach ($opt in $intOptions) {
    $ii = New-Object Windows.Forms.ToolStripMenuItem($opt.Name)
    $ii.Tag = $opt.Val
    if ($opt.Val -eq 0) { $ii.Checked = $true }
    $ii.Add_Click({
        $script:autoTrimIntervalMins = $this.Tag
        $script:lastPeriodicTrimTime = [DateTime]::UtcNow
        foreach ($item in $intItems) { $item.Checked = ($item.Tag -eq $this.Tag) }
    })
    $intItems += $ii
    $autoTrimParent.DropDownItems.Add($ii) | Out-Null
}

$menu.Items.Add($autoTrimParent) | Out-Null
$menu.Items.Add('-') | Out-Null

$cpuItem = New-Object Windows.Forms.ToolStripMenuItem('Show CPU Load')
$cpuItem.CheckOnClick = $true
$cpuItem.Add_Click({ $script:showCpu = $cpuItem.Checked; & $updateUI })
$menu.Items.Add($cpuItem) | Out-Null

$netItem = New-Object Windows.Forms.ToolStripMenuItem('Show Network Speed')
$netItem.CheckOnClick = $true
$netItem.Checked = $true
$netItem.Add_Click({ $script:showNet = $netItem.Checked; & $updateUI })
$menu.Items.Add($netItem) | Out-Null

$textOnlyItem = New-Object Windows.Forms.ToolStripMenuItem('Text-Only (No Background)')
$textOnlyItem.CheckOnClick = $true
$textOnlyItem.Add_Click({ $script:textOnly = $textOnlyItem.Checked; & $updateUI })
$menu.Items.Add($textOnlyItem) | Out-Null

$opacityParent = New-Object Windows.Forms.ToolStripMenuItem('Opacity')
$opLevels = @(
    @{ Name = '100% (Solid)'; Val = 255 },
    @{ Name = '85% (Balanced)'; Val = 215 },
    @{ Name = '65% (Glass)'; Val = 165 },
    @{ Name = '45% (Ghost)'; Val = 115 }
)
$opItems = @()
foreach ($lvl in $opLevels) {
    $subItem = New-Object Windows.Forms.ToolStripMenuItem($lvl.Name)
    $subItem.Tag = $lvl.Val
    if ($lvl.Val -eq 215) { $subItem.Checked = $true }
    $subItem.Add_Click({
        $script:bgAlpha = $this.Tag
        foreach ($oi in $opItems) { $oi.Checked = ($oi.Tag -eq $this.Tag) }
        & $updateUI
    })
    $opItems += $subItem
    $opacityParent.DropDownItems.Add($subItem) | Out-Null
}
$menu.Items.Add($opacityParent) | Out-Null

$menu.Items.Add('-') | Out-Null
$closeItem = $menu.Items.Add('Close Widget')
$closeItem.Add_Click({ $form.Close() })

$form.ContextMenuStrip = $menu
$form.Add_MouseClick({
    if ($_.Button -eq 'Left') { $script:expanded = -not $script:expanded; & $updateUI }
})

$timer = New-Object Windows.Forms.Timer -Property @{ Interval = 2000 }
$timer.Add_Tick($updateUI)
$form.Add_Shown({ & $updateUI })
$timer.Start()
[Windows.Forms.Application]::Run($form)