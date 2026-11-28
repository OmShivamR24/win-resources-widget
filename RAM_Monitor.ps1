Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$winApi = Add-Type -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)]
public struct POINT { public int x; public int y; }

[StructLayout(LayoutKind.Sequential)]
public struct SIZE { public int cx; public int cy; }

[StructLayout(LayoutKind.Sequential, Pack = 1)]
public struct BLENDFUNCTION {
    public byte BlendOp;
    public byte BlendFlags;
    public byte SourceConstantAlpha;
    public byte AlphaFormat;
}

[DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
public static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize, IntPtr hdcSrc, ref POINT pprSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);

[DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
public static extern IntPtr GetDC(IntPtr hWnd);

[DllImport("user32.dll", ExactSpelling = true)]
public static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);

[DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
public static extern IntPtr CreateCompatibleDC(IntPtr hDC);

[DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
public static extern bool DeleteDC(IntPtr hdc);

[DllImport("gdi32.dll", ExactSpelling = true)]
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
$script:showCpu = $false
$script:textOnly = $false
$script:bgAlpha = 215
$script:statusMsg = $null
$script:memStat = New-Object Win32.Native+MEMORYSTATUSEX

# Custom Layered Form (Supports true 32-bit per-pixel alpha transparency)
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
            cp.ExStyle |= 0x00080000; // WS_EX_LAYERED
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

function Get-TopProcesses {
    $ramMap = @{}
    $cpuMap = @{}
    foreach ($p in [System.Diagnostics.Process]::GetProcesses()) {
        $name = $p.ProcessName
        $ramMap[$name] += $p.WorkingSet64
        if ($script:showCpu) {
            try { $cpuMap[$name] += $p.TotalProcessorTime.TotalSeconds } catch {}
        }
    }

    $lines = @("---------------------------------")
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
    return ($lines -join "`n")
}

function Set-LayeredBitmap([Drawing.Bitmap]$bmp, [int]$x, [int]$y) {
    $screenDc = [Win32.Native]::GetDC([IntPtr]::Zero)
    $memDc = [Win32.Native]::CreateCompatibleDC($screenDc)
    $hBitmap = $bmp.GetHbitmap([Drawing.Color]::FromArgb(0))
    $oldBitmap = [Win32.Native]::SelectObject($memDc, $hBitmap)

    $size = New-Object Win32.Native+SIZE
    $size.cx = $bmp.Width
    $size.cy = $bmp.Height

    $pointSource = New-Object Win32.Native+POINT
    $pointSource.x = 0
    $pointSource.y = 0

    $topPos = New-Object Win32.Native+POINT
    $topPos.x = $x
    $topPos.y = $y

    $blend = New-Object Win32.Native+BLENDFUNCTION
    $blend.BlendOp = 0
    $blend.BlendFlags = 0
    $blend.SourceConstantAlpha = 255
    $blend.AlphaFormat = 1

    [Win32.Native]::UpdateLayeredWindow($form.Handle, $screenDc, [ref]$topPos, [ref]$size, $memDc, [ref]$pointSource, 0, [ref]$blend, 2) | Out-Null

    [Win32.Native]::SelectObject($memDc, $oldBitmap) | Out-Null
    [Win32.Native]::DeleteObject($hBitmap) | Out-Null
    [Win32.Native]::DeleteDC($memDc) | Out-Null
    [Win32.Native]::ReleaseDC([IntPtr]::Zero, $screenDc) | Out-Null
}

$updateUI = {
    [Win32.Native]::GlobalMemoryStatusEx($script:memStat) | Out-Null
    $tot  = [math]::Round($script:memStat.ullTotalPhys / 1GB, 1)
    $free = [math]::Round($script:memStat.ullAvailPhys / 1GB, 1)
    $used = [math]::Round($tot - $free, 1)
    $pct  = $script:memStat.dwMemoryLoad

    if ($script:statusMsg) {
        $mainText = $script:statusMsg
        $script:statusMsg = $null
        $mainColor = [Drawing.Color]::FromArgb(255, 56, 189, 248)
    } else {
        if ($script:textOnly) {
            if ($pct -ge 85)     { $mainColor = [Drawing.Color]::FromArgb(255, 255, 42, 109) } # Neon Coral-Red
            elseif ($pct -ge 65) { $mainColor = [Drawing.Color]::FromArgb(255, 255, 183, 3) }  # Vivid Gold-Amber
            else                 { $mainColor = [Drawing.Color]::FromArgb(255, 0, 240, 255) }  # Electric Cyan
            $procColor = [Drawing.Color]::FromArgb(255, 248, 250, 252)
        } else {
            if ($pct -ge 85)     { $mainColor = [Drawing.Color]::FromArgb(255, 248, 113, 113) }
            elseif ($pct -ge 65) { $mainColor = [Drawing.Color]::FromArgb(255, 251, 191, 36) }
            else                 { $mainColor = [Drawing.Color]::FromArgb(255, 52, 211, 153) }
            $procColor = [Drawing.Color]::FromArgb(255, 228, 228, 231)
        }

        $arrow = if ($script:expanded) { 'v' } else { '^' }
        $ramText = "RAM $used/$tot GB ($free GB)"

        if ($script:showCpu) {
            $cpuLoad = [math]::Round((Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average, 0)
            $mainText = "[$arrow] $ramText | CPU $cpuLoad%"
        } else {
            $mainText = "[$arrow] $ramText"
        }
    }

    $procText = if ($script:expanded) { Get-TopProcesses } else { "" }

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
        # Invisible 2% alpha fill catches 100% of clicks across the entire box!
        $hitBrush = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(5, 0, 0, 0))
        $g.FillPath($hitBrush, $path)
    } else {
        $bgBrush = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb($script:bgAlpha, 24, 24, 27))
        $g.FillPath($bgBrush, $path)
        $borderPen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(75, 255, 255, 255), 1)
        $g.DrawPath($borderPen, $path)
    }

    if ($script:textOnly) {
        # Crisp dark contrast halo so neon text pops on both white and black screens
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
}
$brushMain = New-Object Drawing.SolidBrush($mainColor)
$g.DrawString($mainText, $fMain, $brushMain, 10, 6)
if ($script:expanded -and $procText) {
$brushProc = New-Object Drawing.SolidBrush($procColor)
$g.DrawString($procText, $fProc, $brushProc, 10, (6 + $mainSize.Height + 2))
}
$g.Dispose()
$area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$x = $area.Right - $w - 10
$y = $area.Bottom - $h - 10
$form.Size = New-Object Drawing.Size($w, $h)
$form.Location = New-Object Drawing.Point($x, $y)
Set-LayeredBitmap $bmp $x $y
$bmp.Dispose()
}
$menu = New-Object Windows.Forms.ContextMenuStrip
$menu.BackColor = '#27272A'
$menu.ForeColor = 'White'
$trimItem = $menu.Items.Add('Trim Unused RAM')
$trimItem.Add_Click({
[Win32.Native]::GlobalMemoryStatusEx($script:memStat) | Out-Null
$before = $script:memStat.ullAvailPhys
foreach ($p in [System.Diagnostics.Process]::GetProcesses()) {
try { [Win32.Native]::EmptyWorkingSet($p.Handle) | Out-Null } catch {}
}
Start-Sleep -Milliseconds 150
[Win32.Native]::GlobalMemoryStatusEx($script:memStat) | Out-Null
$after = $script:memStat.ullAvailPhys
$freedMB = [math]::Max(0, [math]::Round(($after - $before) / 1MB, 0))
$script:statusMsg = "[*] Trimmed! Freed ~$freedMB MB"
& $updateUI
})
$cpuItem = New-Object Windows.Forms.ToolStripMenuItem('Show CPU Load')
$cpuItem.CheckOnClick = $true
$cpuItem.Add_Click({
$script:showCpu = $cpuItem.Checked
& $updateUI
})
$menu.Items.Add($cpuItem) | Out-Null
$textOnlyItem = New-Object Windows.Forms.ToolStripMenuItem('Text-Only (No Background)')
$textOnlyItem.CheckOnClick = $true
$textOnlyItem.Add_Click({
$script:textOnly = $textOnlyItem.Checked
& $updateUI
})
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
    if ($_.Button -eq 'Left') {
        $script:expanded = -not $script:expanded
        & $updateUI
    } elseif ($_.Button -eq 'Middle') {
        $script:showCpu = -not $script:showCpu
        $cpuItem.Checked = $script:showCpu
        & $updateUI
    }
})
$timer = New-Object Windows.Forms.Timer -Property @{ Interval = 2000 }
$timer.Add_Tick($updateUI)
$form.Add_Shown({ & $updateUI })
$timer.Start()
[Windows.Forms.Application]::Run($form)
