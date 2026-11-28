Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# Native Windows APIs: DWM corners, PSAPI RAM trim, and ultra-fast Kernel32 memory status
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

$form = New-Object Windows.Forms.Form -Property @{
    FormBorderStyle = 'None'
    TopMost = $true
    BackColor = '#18181B'
    Opacity = 0.85
    StartPosition = 'Manual'
    AutoSize = $true
    AutoSizeMode = 'GrowAndShrink'
    MinimumSize = New-Object Drawing.Size(0, 0)
    ShowInTaskbar = $false
}

$form.Add_HandleCreated({
    $pref = 2 # DWMWCP_ROUND
    [Win32.Native]::DwmSetWindowAttribute($form.Handle, 33, [ref]$pref, 4)
})

# Hairline border (hidden automatically in Text-Only mode)
$form.Add_Paint({
    if (-not $script:textOnly) {
        $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(75, 255, 255, 255), 1)
        $_.Graphics.DrawRectangle($pen, 0, 0, $form.Width - 1, $form.Height - 1)
    }
})

$panel = New-Object Windows.Forms.FlowLayoutPanel -Property @{
    FlowDirection = 'TopDown'
    AutoSize = $true
    AutoSizeMode = 'GrowAndShrink'
    WrapContents = $false
    Margin = New-Object Windows.Forms.Padding(0)
    Padding = New-Object Windows.Forms.Padding(8, 5, 8, 5)
}
$form.Controls.Add($panel)

$fontNormal = New-Object Drawing.Font('Cascadia Mono', 8.5, [Drawing.FontStyle]::Regular)
$fontBold   = New-Object Drawing.Font('Cascadia Mono', 9.0, [Drawing.FontStyle]::Bold)

$mainLabel = New-Object Windows.Forms.Label -Property @{
    ForeColor = '#34D399'
    Font = $fontNormal
    AutoSize = $true
    Margin = New-Object Windows.Forms.Padding(0)
    Cursor = [Windows.Forms.Cursors]::Hand
}
$panel.Controls.Add($mainLabel)

$procLabel = New-Object Windows.Forms.Label -Property @{
    ForeColor = '#D4D4D8'
    Font = New-Object Drawing.Font('Cascadia Mono', 8, [Drawing.FontStyle]::Regular)
    AutoSize = $true
    Visible = $false
    Margin = New-Object Windows.Forms.Padding(0, 4, 0, 0)
    Cursor = [Windows.Forms.Cursors]::Hand
}
$panel.Controls.Add($procLabel)

# Fast single-pass process aggregator for instant expansion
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

# Core UI update & positioning function
$updateUI = {
    [Win32.Native]::GlobalMemoryStatusEx($script:memStat) | Out-Null
    $tot  = [math]::Round($script:memStat.ullTotalPhys / 1GB, 1)
    $free = [math]::Round($script:memStat.ullAvailPhys / 1GB, 1)
    $used = [math]::Round($tot - $free, 1)
    $pct  = $script:memStat.dwMemoryLoad

    if ($script:statusMsg) {
        $mainLabel.ForeColor = '#38BDF8'
        $mainLabel.Text = $script:statusMsg
        $script:statusMsg = $null
    } else {
        if ($script:textOnly) {
            # Ultra-sharp neon colors visible on both dark & white backgrounds
            if ($pct -ge 85) { $mainLabel.ForeColor = '#FF0055' }      # Vivid Neon Crimson
            elseif ($pct -ge 65) { $mainLabel.ForeColor = '#FF6B00' }  # Vivid Electric Orange
            else { $mainLabel.ForeColor = '#00E5FF' }                  # Razor-Sharp Electric Cyan
            $procLabel.ForeColor = '#00E5FF'
        } else {
            if ($pct -ge 85) { $mainLabel.ForeColor = '#F87171' }
            elseif ($pct -ge 65) { $mainLabel.ForeColor = '#FBBF24' }
            else { $mainLabel.ForeColor = '#34D399' }
            $procLabel.ForeColor = '#D4D4D8'
        }

        $arrow = if ($script:expanded) { 'v' } else { '^' }
        $ramText = "RAM $used/$tot GB ($free GB)"

        if ($script:showCpu) {
            $cpuLoad = [math]::Round((Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average, 0)
            $mainLabel.Text = "[$arrow] $ramText | CPU $cpuLoad%"
        } else {
            $mainLabel.Text = "[$arrow] $ramText"
        }
    }

    if ($script:expanded) {
        $procLabel.Text = Get-TopProcesses
        $procLabel.Visible = $true
    } else {
        $procLabel.Visible = $false
    }

    $form.PerformLayout()
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.Location = New-Object Drawing.Point(($area.Right - $form.Width - 10), ($area.Bottom - $form.Height - 10))
}

# Clean Right-Click Context Menu
$menu = New-Object Windows.Forms.ContextMenuStrip
$menu.BackColor = '#27272A'
$menu.ForeColor = 'White'

# 1. Trim RAM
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

# 2. Show CPU Load
$cpuItem = New-Object Windows.Forms.ToolStripMenuItem('Show CPU Load')
$cpuItem.CheckOnClick = $true
$cpuItem.Add_Click({
    $script:showCpu = $cpuItem.Checked
    & $updateUI
})
$menu.Items.Add($cpuItem) | Out-Null

# 3. Text-Only Mode (No Background)
$textOnlyItem = New-Object Windows.Forms.ToolStripMenuItem('Text-Only (No Background)')
$textOnlyItem.CheckOnClick = $true
$textOnlyItem.Add_Click({
    $script:textOnly = $textOnlyItem.Checked
    if ($script:textOnly) {
        $script:savedOpacity = $form.Opacity
        $form.BackColor = '#010101'
        $form.TransparencyKey = '#010101'
        $form.Opacity = 1.0
        $mainLabel.Font = $fontBold
        $procLabel.Font = $fontBold
    } else {
        $form.TransparencyKey = [Drawing.Color]::Empty
        $form.BackColor = '#18181B'
        $form.Opacity = $script:savedOpacity
        $mainLabel.Font = $fontNormal
        $procLabel.Font = $fontNormal
    }
    $form.Invalidate()
    & $updateUI
})
$menu.Items.Add($textOnlyItem) | Out-Null

# 4. Single-Row Nested Opacity Submenu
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
        if (-not $script:textOnly) { $form.Opacity = $this.Tag }
        foreach ($oi in $opItems) { $oi.Checked = ($oi.Tag -eq $this.Tag) }
    })
    $opItems += $subItem
    $opacityParent.DropDownItems.Add($subItem) | Out-Null
}
$menu.Items.Add($opacityParent) | Out-Null

$menu.Items.Add('-') | Out-Null
$closeItem = $menu.Items.Add('Close Widget')
$closeItem.Add_Click({ $form.Close() })

$form.ContextMenuStrip = $menu
$mainLabel.ContextMenuStrip = $menu
$procLabel.ContextMenuStrip = $menu

# Mouse click handler: Left = Expand/Collapse, Middle = CPU toggle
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
$mainLabel.Add_MouseClick($handleClicks)
$procLabel.Add_MouseClick($handleClicks)

$timer = New-Object Windows.Forms.Timer -Property @{ Interval = 2000 }
$timer.Add_Tick($updateUI)

& $updateUI
$timer.Start()
$form.ShowDialog()
