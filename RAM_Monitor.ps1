Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# Native Windows APIs: DWM for rounded corners + PSAPI for safe RAM working-set trimming
$winApi = Add-Type -MemberDefinition @'
[DllImport("dwmapi.dll")]
public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

[DllImport("psapi.dll")]
public static extern bool EmptyWorkingSet(IntPtr hProcess);
'@ -Name 'Native' -Namespace 'Win32' -PassThru

$script:expanded = $false
$script:showCpu = $false
$script:statusMsg = $null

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

# Subtle hairline glass border
$form.Add_Paint({
    $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(75, 255, 255, 255), 1)
    $_.Graphics.DrawRectangle($pen, 0, 0, $form.Width - 1, $form.Height - 1)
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

$mainLabel = New-Object Windows.Forms.Label -Property @{
    ForeColor = '#34D399'
    Font = New-Object Drawing.Font('Cascadia Mono', 8.5, [Drawing.FontStyle]::Regular)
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

# Core UI update & positioning function
$updateUI = {
    $os = Get-CimInstance Win32_OperatingSystem
    $tot = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    $free = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    $used = [math]::Round($tot - $free, 1)
    $pct = ($used / $tot) * 100

    if ($script:statusMsg) {
        $mainLabel.ForeColor = '#38BDF8' # Sky Blue flash for trim confirmation
        $mainLabel.Text = $script:statusMsg
        $script:statusMsg = $null
    } else {
        if ($pct -ge 85) { $mainLabel.ForeColor = '#F87171' }
        elseif ($pct -ge 65) { $mainLabel.ForeColor = '#FBBF24' }
        else { $mainLabel.ForeColor = '#34D399' }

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
        $procs = Get-Process | Group-Object ProcessName
        $lines = @("---------------------------------")

        $topRam = $procs | ForEach-Object {
            [PSCustomObject]@{
                Name = $_.Name
                RAM  = [math]::Round(($_.Group | Measure-Object WorkingSet64 -Sum).Sum / 1MB, 0)
            }
        } | Sort-Object RAM -Descending | Select-Object -First 3

        $lines += "TOP RAM:"
        foreach ($p in $topRam) {
            $n = if ($p.Name.Length -gt 16) { $p.Name.Substring(0, 13) + '...' } else { $p.Name.PadRight(16) }
            $lines += " $n $($p.RAM) MB"
        }

        if ($script:showCpu) {
            $topCpu = $procs | ForEach-Object {
                [PSCustomObject]@{
                    Name = $_.Name
                    CPU  = [math]::Round(($_.Group | Measure-Object CPU -Sum).Sum, 1)
                }
            } | Sort-Object CPU -Descending | Select-Object -First 3

            $lines += "TOP CPU (Total Secs):"
            foreach ($p in $topCpu) {
                $n = if ($p.Name.Length -gt 16) { $p.Name.Substring(0, 13) + '...' } else { $p.Name.PadRight(16) }
                $lines += " $n $($p.CPU)s"
            }
        }

        $procLabel.Text = ($lines -join "`n")
        $procLabel.Visible = $true
    } else {
        $procLabel.Visible = $false
    }

    $form.PerformLayout()
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.Location = New-Object Drawing.Point(($area.Right - $form.Width - 10), ($area.Bottom - $form.Height - 10))
}

# Right-click context menu (100% trackpad-friendly)
$menu = New-Object Windows.Forms.ContextMenuStrip
$menu.BackColor = '#27272A'
$menu.ForeColor = 'White'

# 1. One-Click Trim RAM action
$trimItem = $menu.Items.Add('Trim Unused RAM')
$trimItem.Add_Click({
    $before = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory
    Get-Process | ForEach-Object {
        try { [Win32.Native]::EmptyWorkingSet($_.Handle) | Out-Null } catch {}
    }
    Start-Sleep -Milliseconds 300
    $after = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory
    $freedMB = [math]::Max(0, [math]::Round(($after - $before) / 1024, 0))
    $script:statusMsg = "[*] Trimmed! Freed ~$freedMB MB"
    & $updateUI
})

# 2. Checkable CPU Toggle in Right-Click Menu
$cpuItem = New-Object Windows.Forms.ToolStripMenuItem('Show CPU Load')
$cpuItem.CheckOnClick = $true
$cpuItem.Add_Click({
    $script:showCpu = $cpuItem.Checked
    & $updateUI
})
$menu.Items.Add($cpuItem) | Out-Null

$menu.Items.Add('-') | Out-Null

# 3. Opacity controls with active checkmark
$opLevels = @(
    @{ Name = 'Opacity: 100% (Solid)'; Val = 1.0 },
    @{ Name = 'Opacity: 85% (Balanced)'; Val = 0.85 },
    @{ Name = 'Opacity: 65% (Glass)'; Val = 0.65 },
    @{ Name = 'Opacity: 45% (Ghost)'; Val = 0.45 }
)
$opItems = @()
foreach ($lvl in $opLevels) {
    $item = New-Object Windows.Forms.ToolStripMenuItem($lvl.Name)
    $item.Tag = $lvl.Val
    if ($lvl.Val -eq 0.85) { $item.Checked = $true }
    $item.Add_Click({
        $form.Opacity = $this.Tag
        foreach ($oi in $opItems) { $oi.Checked = ($oi.Tag -eq $this.Tag) }
    })
    $opItems += $item
    $menu.Items.Add($item) | Out-Null
}

$menu.Items.Add('-') | Out-Null
$closeItem = $menu.Items.Add('Close Widget')
$closeItem.Add_Click({ $form.Close() })

$form.ContextMenuStrip = $menu
$mainLabel.ContextMenuStrip = $menu
$procLabel.ContextMenuStrip = $menu

# Mouse click handler: Left = Expand/Collapse (Trackpad tap), Middle = Bonus shortcut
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