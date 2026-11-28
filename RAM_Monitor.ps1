Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$form = New-Object Windows.Forms.Form -Property @{
    FormBorderStyle = 'None'; TopMost = $true; BackColor = '#1E1E1E';
    StartPosition = 'Manual'; Location = '10,10'; AutoSize = $true; ShowInTaskbar = $false
}
$label = New-Object Windows.Forms.Label -Property @{
    ForeColor = 'White'; Font = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold);
    AutoSize = $true; Padding = '6,4,6,4'
}
$form.Controls.Add($label)

# Allow dragging the widget with your mouse
$label.Add_MouseDown({ if ($_.Button -eq 'Left') { $script:drag = $true; $script:pt = $_.Location } })
$label.Add_MouseMove({ if ($script:drag) { $form.Left += $_.X - $script:pt.X; $form.Top += $_.Y - $script:pt.Y } })
$label.Add_MouseUp({ $script:drag = $false })

# Update numbers every 2 seconds
$timer = New-Object Windows.Forms.Timer -Property @{ Interval = 2000 }
$timer.Add_Tick({
    $os = Get-CimInstance Win32_OperatingSystem
    $tot = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    $free = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    $used = [math]::Round($tot - $free, 1)
    $label.Text = "$used / $tot GB ($free GB left)"
})
$timer.Start(); $form.ShowDialog()