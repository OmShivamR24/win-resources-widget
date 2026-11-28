Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$form = New-Object Windows.Forms.Form -Property @{
    FormBorderStyle = 'None'; TopMost = $true; BackColor = '#1C1C1C';
    StartPosition = 'Manual'; AutoSize = $true; ShowInTaskbar = $false
}
$label = New-Object Windows.Forms.Label -Property @{
    ForeColor = 'White'; Font = New-Object Drawing.Font('Segoe UI', 9.5, [Drawing.FontStyle]::Regular);
    AutoSize = $true; Padding = '6,6,6,6'
}
$form.Controls.Add($label)

# Right-click to close
$label.Add_MouseClick({ if ($_.Button -eq 'Right') { $form.Close() } })

# Update numbers and keep snapped near the clock
$timer = New-Object Windows.Forms.Timer -Property @{ Interval = 2000 }
$timer.Add_Tick({
    $os = Get-CimInstance Win32_OperatingSystem
    $tot = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    $free = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    $used = [math]::Round($tot - $free, 1)
    $label.Text = "$used / $tot GB ($free GB)"
    
    $scr = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $form.Location = New-Object Drawing.Point(($scr.Width - $form.Width - 220), ($scr.Height - $form.Height - 6))
})
$timer.Start(); $form.ShowDialog()