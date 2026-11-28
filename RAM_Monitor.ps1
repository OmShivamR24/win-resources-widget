Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# Load Windows 11 DWM API for rounded corners
$dwm = Add-Type -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);' -Name 'DWM' -Namespace 'Win32' -PassThru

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

# Apply Windows 11 native rounded corners
$form.Add_HandleCreated({
    $pref = 2 # DWMWCP_ROUND
    [Win32.DWM]::DwmSetWindowAttribute($form.Handle, 33, [ref]$pref, 4)
})

# Draw a subtle hairline border around the pill
$form.Add_Paint({
    $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(70, 255, 255, 255), 1)
    $_.Graphics.DrawRectangle($pen, 0, 0, $form.Width - 1, $form.Height - 1)
})

$label = New-Object Windows.Forms.Label -Property @{
    ForeColor = '#34D399'
    Font = New-Object Drawing.Font('Cascadia Mono', 8.5, [Drawing.FontStyle]::Regular)
    AutoSize = $true
    Padding = New-Object Windows.Forms.Padding(8, 4, 8, 4)
}
$form.Controls.Add($label)

# Right-click to close
$label.Add_MouseClick({ if ($_.Button -eq 'Right') { $form.Close() } })

# Update numbers, color-code by usage, and snap to bottom-right
$timer = New-Object Windows.Forms.Timer -Property @{ Interval = 2000 }
$timer.Add_Tick({
    $os = Get-CimInstance Win32_OperatingSystem
    $tot = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    $free = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    $used = [math]::Round($tot - $free, 1)
    $pct = ($used / $tot) * 100

    # Shift text color based on RAM load
    if ($pct -ge 85) { $label.ForeColor = '#F87171' }      # Soft Red (High)
    elseif ($pct -ge 65) { $label.ForeColor = '#FBBF24' }  # Warm Amber (Moderate)
    else { $label.ForeColor = '#34D399' }                  # Mint Green (Healthy)

    $label.Text = "RAM  $used / $tot GB ($free GB)"
    
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.Location = New-Object Drawing.Point(($area.Right - $form.Width - 10), ($area.Bottom - $form.Height - 10))
})

$timer.Start()
$form.ShowDialog()
