Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# Windows 11 DWM API for native rounded corners
$dwm = Add-Type -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);' -Name 'DWM' -Namespace 'Win32' -PassThru

$script:expanded = $false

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
    [Win32.DWM]::DwmSetWindowAttribute($form.Handle, 33, [ref]$pref, 4)
})

# Subtle hairline glass border
$form.Add_Paint({
    $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(75, 255, 255, 255), 1)
    $_.Graphics.DrawRectangle($pen, 0, 0, $form.Width - 1, $form.Height - 1)
})

# Layout container for main pill + expandable top 3 list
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

# Right-click context menu for Opacity & Exit
$menu = New-Object Windows.Forms.ContextMenuStrip
$menu.BackColor = '#27272A'
$menu.ForeColor = 'White'

$opLevels = @(
    @{ Name = 'Opacity: 100% (Solid)'; Val = 1.0 },
    @{ Name = 'Opacity: 85% (Balanced)'; Val = 0.85 },
    @{ Name = 'Opacity: 65% (Glass)'; Val = 0.65 },
    @{ Name = 'Opacity: 45% (Ghost)'; Val = 0.45 }
)

foreach ($lvl in $opLevels) {
    $item = $menu.Items.Add($lvl.Name)
    $item.Tag = $lvl.Val
    $item.Add_Click({ $form.Opacity = $this.Tag })
}

$menu.Items.Add('-') | Out-Null
$closeItem = $menu.Items.Add('Close Widget')
$closeItem.Add_Click({ $form.Close() })

$form.ContextMenuStrip = $menu
$mainLabel.ContextMenuStrip = $menu
$procLabel.ContextMenuStrip = $menu

# Core update & positioning function
$updateUI = {
    $os = Get-CimInstance Win32_OperatingSystem
    $tot = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    $free = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    $used = [math]::Round($tot - $free, 1)
    $pct = ($used / $tot) * 100

    if ($pct -ge 85) { $mainLabel.ForeColor = '#F87171' }
    elseif ($pct -ge 65) { $mainLabel.ForeColor = '#FBBF24' }
    else { $mainLabel.ForeColor = '#34D399' }

    $arrow = if ($script:expanded) { 'v' } else { '^' }
    $mainLabel.Text = "[$arrow] RAM  $used / $tot GB ($free GB)"

    if ($script:expanded) {
        $top3 = Get-Process | Group-Object ProcessName | ForEach-Object {
            [PSCustomObject]@{
                Name = $_.Name
                RAM  = [math]::Round(($_.Group | Measure-Object WorkingSet64 -Sum).Sum / 1MB, 0)
            }
        } | Sort-Object RAM -Descending | Select-Object -First 3

        $lines = @("---------------------------")
        foreach ($p in $top3) {
            $n = if ($p.Name.Length -gt 16) { $p.Name.Substring(0, 13) + '...' } else { $p.Name.PadRight(16) }
            $lines += "$n $($p.RAM) MB"
        }
        $procLabel.Text = ($lines -join "`n")
        $procLabel.Visible = $true
    } else {
        $procLabel.Visible = $false
    }

    # Re-anchor cleanly to bottom-right corner whenever size changes
    $form.PerformLayout()
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.Location = New-Object Drawing.Point(($area.Right - $form.Width - 10), ($area.Bottom - $form.Height - 10))
}

# Toggle expand/collapse on Left-Click
$toggleExpand = {
    if ($_.Button -eq 'Left') {
        $script:expanded = -not $script:expanded
        & $updateUI
    }
}
$mainLabel.Add_MouseClick($toggleExpand)
$procLabel.Add_MouseClick($toggleExpand)

$timer = New-Object Windows.Forms.Timer -Property @{ Interval = 2000 }
$timer.Add_Tick($updateUI)

# Run immediately on launch
& $updateUI
$timer.Start()
$form.ShowDialog()
