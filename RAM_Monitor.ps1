Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# Native Windows APIs: DWM corners, PSAPI RAM trim, and Kernel32 memory status
$winApi = Add-Type -MemberDefinition @'
[DllImport("dwmapi.dll")]
public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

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
$script:savedOpacity = 0.85
$script:statusMsg = $null
$script:memStat = New-Object Win32.Native+MEMORYSTATUSEX

# 1. Hit-Box & Background Form (Catches 100% of clicks across the entire box)
$bgForm = New-Object Windows.Forms.Form -Property @{
    FormBorderStyle = 'None'
    TopMost = $true
    BackColor = '#18181B'
    Opacity = 0.85
    StartPosition = 'Manual'
    ShowInTaskbar = $false
    Cursor = [Windows.Forms.Cursors]::Hand
}

$bgForm.Add_HandleCreated({
    $pref = 2 # DWMWCP_ROUND
    [Win32.Native]::DwmSetWindowAttribute($bgForm.Handle, 33, [ref]$pref, 4)
})

$bgForm.Add_Paint({
    if (-not $script:textOnly) {
        $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(80, 255, 255, 255), 1)
        $_.Graphics.DrawRectangle($pen, 0, 0, $bgForm.Width - 1, $bgForm.Height - 1)
    }
})

# 2. Crisp Text Overlay Form (Always 100% opaque, sharp anti-aliased text)
$textForm = New-Object Windows.Forms.Form -Property @{
    FormBorderStyle = 'None'
    TopMost = $true
    BackColor = '#010101'
    TransparencyKey = '#010101'
    Opacity = 1.0
    StartPosition = 'Manual'
    ShowInTaskbar = $false
    Cursor = [Windows.Forms.Cursors]::Hand
    Owner = $bgForm
}

# Enable double-buffering on textForm to eliminate flicker
$propInfo = [Windows.Forms.Control].GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance,NonPublic')
$propInfo.SetValue($textForm, $true, $null)

$script:mainText = ""
$script:procText = ""
$script:mainColor = [Drawing.ColorTranslator]::FromHtml('#34D399')
$script:procColor = [Drawing.ColorTranslator]::FromHtml('#E4E4E7')

$fontMainPill = New-Object Drawing.Font('Cascadia Mono', 8.5, [Drawing.FontStyle]::Regular)
$fontMainBold = New-Object Drawing.Font('Cascadia Mono', 9.0, [Drawing.FontStyle]::Bold)
$fontProc     = New-Object Drawing.Font('Cascadia Mono', 8.0, [Drawing.FontStyle]::Regular)
$fontProcBold = New-Object Drawing.Font('Cascadia Mono', 8.0, [Drawing.FontStyle]::Bold)

# Custom sharp GDI+ painter
$textForm.Add_Paint({
    $g = $_.Graphics
    $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAliasGridFit

    $fMain = if ($script:textOnly) { $fontMainBold } else { $fontMainPill }
    $fProc = if ($script:textOnly) { $fontProcBold } else { $fontProc }

    $brushMain = New-Object Drawing.SolidBrush($script:mainColor)
    $g.DrawString($script:mainText, $fMain, $brushMain, 8, 5)

    if ($script:expanded -and $script:procText) {
        $mainH = $g.MeasureString($script:mainText, $fMain).Height
        $brushProc = New-Object Drawing.SolidBrush($script:procColor)
        $g.DrawString($script:procText, $fProc, $brushProc, 8, (5 + $mainH + 3))
    }
})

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

$updateUI = {
    [Win32.Native]::GlobalMemoryStatusEx($script:memStat) | Out-Null
    $tot  = [math]::Round($script:memStat.ullTotalPhys / 1GB, 1)
    $free = [math]::Round($script:memStat.ullAvailPhys / 1GB, 1)
    $used = [math]::Round($tot - $free, 1)
    $pct  = $script:memStat.dwMemoryLoad

    if ($script:statusMsg) {
        $script:mainColor = [Drawing.ColorTranslator]::FromHtml('#0284C7')
        $script:mainText  = $script:statusMsg
        $script:statusMsg = $null
    } else {
        if ($script:textOnly) {
            # High-saturation punchy colors visible on both white & dark backgrounds
            if ($pct -ge 85)     { $hex = '#E11D48' } # Vivid Crimson Red
            elseif ($pct -ge 65) { $hex = '#D97706' } # Deep Saturated Amber-Orange
            else                 { $hex = '#0066FF' } # Electric Cobalt Blue
            $script:mainColor = [Drawing.ColorTranslator]::FromHtml($hex)
            $script:procColor = [Drawing.ColorTranslator]::FromHtml('#1E293B')
        } else {
            if ($pct -ge 85)     { $hex = '#F87171' }
            elseif ($pct -ge 65) { $hex = '#FBBF24' }
            else                 { $hex = '#34D399' }
            $script:mainColor = [Drawing.ColorTranslator]::FromHtml($hex)
            $script:procColor = [Drawing.ColorTranslator]::FromHtml('#E4E4E7')
        }

        $arrow = if ($script:expanded) { 'v' } else { '^' }
        $ramText = "RAM $used/$tot GB ($free GB)"

        if ($script:showCpu) {
            $cpuLoad = [math]::Round((Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average, 0)
            $script:mainText = "[$arrow] $ramText | CPU $cpuLoad%"
        } else {
            $script:mainText = "[$arrow] $ramText"
        }
    }

    if ($script:expanded) {
        $script:procText = Get-TopProcesses
    } else {
        $script:procText = ""
    }

    # Measure exact text dimensions and size both synced windows identically
    $g = $textForm.CreateGraphics()
    $fMain = if ($script:textOnly) { $fontMainBold } else { $fontMainPill }
    $fProc = if ($script:textOnly) { $fontProcBold } else { $fontProc }

    $mainSize = $g.MeasureString($script:mainText, $fMain)
    $w = [math]::Ceiling($mainSize.Width) + 16
    $h = [math]::Ceiling($mainSize.Height) + 10

    if ($script:expanded -and $script:procText) {
        $procSize = $g.MeasureString($script:procText, $fProc)
        $w = [math]::Max($w, [math]::Ceiling($procSize.Width) + 16)
        $h += [math]::Ceiling($procSize.Height) + 4
    }
    $g.Dispose()

    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $loc = New-Object Drawing.Point(($area.Right - $w - 10), ($area.Bottom - $h - 10))
    $sz  = New-Object Drawing.Size($w, $h)

    $bgForm.Size = $sz
    $bgForm.Location = $loc
    $textForm.Size = $sz
    $textForm.Location = $loc

    $bgForm.Invalidate()
    $textForm.Invalidate()
}

# Right-Click Context Menu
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
    if ($script:textOnly) {
        $script:savedOpacity = $bgForm.Opacity
        # Keep 3% opacity on bgForm so the entire box still catches 100% of clicks!
        $bgForm.Opacity = 0.03
    } else {
        $bgForm.Opacity = $script:savedOpacity
    }
    & $updateUI
})
$menu.Items.Add($textOnlyItem) | Out-Null

# Nested Opacity Submenu
$opacityParent = New-Object Windows.Forms.ToolStripMenuItem('Opacity')
$opLevels = @(
    @{ Name = '100% (Solid)'; Val = 1.0 },
    @{ Name = '85% (Balanced)'; Val = 0.85 },
    @{ Name = '65% (Glass)'; Val = 0.65 },
    @{ Name = '45% (Ghost)'; Val = 0.45 }
)
$opItems = @()
foreach ($lvl in $opLevels) {
    $subItem = New-Object Windows.Forms.ToolStripMenuItem($lvl.Name)
    $subItem.Tag = $lvl.Val
    if ($lvl.Val -eq 0.85) { $subItem.Checked = $true }
    $subItem.Add_Click({
$script:savedOpacity = $this.Tag
if (-not $script:textOnly) { $bgForm.Opacity = $this.Tag }
foreach ($oi in $opItems) { $oi.Checked = ($oi.Tag -eq $this.Tag) }
})
$opItems += $subItem
$opacityParent.DropDownItems.Add($subItem) | Out-Null
}
$menu.Items.Add($opacityParent) | Out-Null
$menu.Items.Add('-') | Out-Null
$closeItem = $menu.Items.Add('Close Widget')
$closeItem.Add_Click({
$textForm.Close()
$bgForm.Close()
})
$bgForm.ContextMenuStrip = $menu
$textForm.ContextMenuStrip = $menu

# Attach click handler to BOTH forms so every single pixel responds instantly
$handleClicks = {
    if ($_.Button -eq 'Left') {
        $script:expanded = -not $script:expanded
        & $updateUI
    } elseif ($_.Button -eq 'Middle') {
        $script:showCpu = -not $script:showCpu
        $cpuItem.Checked = $script:showCpu
        & $updateUI
    }
}
$bgForm.Add_MouseClick($handleClicks)
$textForm.Add_MouseClick($handleClicks)
$timer = New-Object Windows.Forms.Timer -Property @{ Interval = 2000 }
$timer.Add_Tick($updateUI)
& $updateUI
$timer.Start()
$textForm.Show()
[Windows.Forms.Application]::Run($bgForm)
