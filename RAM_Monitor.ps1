Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$form = New-Object Windows.Forms.Form -Property @{
    FormBorderStyle = 'None'
    TopMost = $true
    BackColor = '#1C1C1C'
    Opacity = 0.78
    StartPosition = 'Manual'
    AutoSize = $true
    AutoSizeMode = 'GrowAndShrink'
    MinimumSize = New-Object Drawing.Size(0, 0)
    ShowInTaskbar = $false
}

$label = New-Object Windows.Forms.Label -Property @{
    ForeColor = 'White'
    Font = New-Object Drawing.Font('Segoe UI', 8.5, [Drawing.FontStyle]::Regular)
    AutoSize = $true
    Padding = New-Object Windows.Forms.Padding(6, 3, 6, 3)
}
$form.Controls.Add($label)

# Right-click the widget anytime to close it
$label.Add_MouseClick({ if ($_.Button -eq 'Right') { $form.Close() } })

# Update numbers and snap to bottom-right corner above the taskbar
$timer = New-Object Windows.Forms.Timer -Property @{ Interval = 2000 }
$timer.Add_Tick({
    $os = Get-CimInstance Win32_OperatingSystem
    $tot = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    $free = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    $used = [math]::Round($tot - $free, 1)
    $label.Text = "$used / $tot GB ($free GB)"
    
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.Location = New-Object Drawing.Point(($area.Right - $form.Width - 8), ($area.Bottom - $form.Height - 8))
})

$timer.Start()
$form.ShowDialog()