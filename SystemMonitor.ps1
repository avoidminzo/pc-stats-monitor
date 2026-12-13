#requires -version 5.1
<#
    System Monitor - lightweight always-on-top desktop widget for Windows.

    Shows live CPU load, RAM usage and system disk (SSD) usage.
    No installation required: it runs on the built-in Windows PowerShell 5.1.

    Usage:
        powershell -NoProfile -ExecutionPolicy Bypass -File .\SystemMonitor.ps1
    or double click SystemMonitor.vbs (runs without a console window).
#>
param([switch]$SelfTest)

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms

$script:AppDir = $PSScriptRoot
if (-not $script:AppDir) { $script:AppDir = (Get-Location).Path }

# ---------------------------------------------------------------------------
#  Single instance guard
# ---------------------------------------------------------------------------
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\SystemMonitorWidget', [ref]$createdNew)
if (-not $createdNew) { exit }

# ---------------------------------------------------------------------------
#  Settings (corner + opacity are remembered between runs)
# ---------------------------------------------------------------------------
$script:SettingsDir  = Join-Path $env:APPDATA 'SystemMonitorWidget'
$script:SettingsFile = Join-Path $script:SettingsDir 'settings.json'
$script:Settings = [ordered]@{ Corner = 'TopCenter'; Opacity = 0.97; Expanded = $false }

if (Test-Path $script:SettingsFile) {
    try {
        $loaded = Get-Content -Raw -LiteralPath $script:SettingsFile | ConvertFrom-Json
        if ($loaded.Corner) { $script:Settings['Corner'] = [string]$loaded.Corner }
        if ($null -ne $loaded.Opacity) { $script:Settings['Opacity'] = [double]$loaded.Opacity }
        if ($null -ne $loaded.Expanded) { $script:Settings['Expanded'] = [bool]$loaded.Expanded }
    } catch { }
}

$script:SuppressSave = $SelfTest
function Save-Settings {
    if ($script:SuppressSave) { return }
    try {
        if (-not (Test-Path $script:SettingsDir)) {
            New-Item -ItemType Directory -Path $script:SettingsDir -Force | Out-Null
        }
        $script:Settings | ConvertTo-Json | Set-Content -LiteralPath $script:SettingsFile -Encoding UTF8
    } catch { }
}

$script:StartupLnk   = Join-Path ([Environment]::GetFolderPath('Startup')) 'System Monitor Widget.lnk'
$script:LauncherPath = Join-Path $script:AppDir 'SystemMonitor.vbs'

# ---------------------------------------------------------------------------
#  Brushes
# ---------------------------------------------------------------------------
$script:BrushCache = @{}
function Get-Brush([string]$hex) {
    if (-not $script:BrushCache.ContainsKey($hex)) {
        $script:BrushCache[$hex] = [Windows.Media.BrushConverter]::new().ConvertFromString($hex)
    }
    return $script:BrushCache[$hex]
}

function Set-MiniColor($run, [double]$pct) {
    if ($pct -ge 90) { $run.Foreground = Get-Brush '#F87171' }
    elseif ($pct -ge 70) { $run.Foreground = Get-Brush '#FBBF24' }
    else { $run.Foreground = Get-Brush '#E9EEF6' }
}

# ---------------------------------------------------------------------------
#  UI
# ---------------------------------------------------------------------------
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="System Monitor"
        WindowStyle="None"
        AllowsTransparency="True"
        Background="Transparent"
        ShowInTaskbar="False"
        Topmost="True"
        ResizeMode="NoResize"
        SizeToContent="WidthAndHeight"
        WindowStartupLocation="Manual"
        ShowActivated="False"
        UseLayoutRounding="True"
        TextOptions.TextFormattingMode="Display">
  <Border x:Name="Root" CornerRadius="16" BorderBrush="#26FFFFFF" BorderThickness="1">
    <Border.Background>
      <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
        <GradientStop Color="#F2161C26" Offset="0"/>
        <GradientStop Color="#F2090C11" Offset="1"/>
      </LinearGradientBrush>
    </Border.Background>
    <Border.Effect>
      <DropShadowEffect BlurRadius="22" ShadowDepth="4" Opacity="0.65" Color="#000000"/>
    </Border.Effect>

    <StackPanel>
    <StackPanel x:Name="ExpandedPanel" Visibility="Collapsed">
    <StackPanel Width="250" Margin="16,12,16,14">

      <!-- header -->
      <Grid Margin="0,0,0,12">
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <Ellipse Width="6" Height="6" Fill="#4ADE80" Margin="0,0,8,0"/>
          <TextBlock Text="SYSTEM MONITOR" FontFamily="Segoe UI" FontSize="10" FontWeight="Bold"
                     Foreground="#8B96A8" VerticalAlignment="Center"/>
        </StackPanel>
        <Button x:Name="CloseBtn" Content="&#x2715;" Width="18" Height="18" Padding="0"
                HorizontalAlignment="Right" VerticalAlignment="Center"
                FontFamily="Segoe UI" FontSize="9" Foreground="#7C8799"
                Background="Transparent" BorderThickness="0" Cursor="Hand" Focusable="False">
          <Button.Template>
            <ControlTemplate TargetType="Button">
              <Border x:Name="b" Background="Transparent" CornerRadius="4">
                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
              <ControlTemplate.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                  <Setter TargetName="b" Property="Background" Value="#33FF5C5C"/>
                </Trigger>
              </ControlTemplate.Triggers>
            </ControlTemplate>
          </Button.Template>
        </Button>
      </Grid>

      <!-- CPU -->
      <Grid>
        <TextBlock Text="CPU" FontFamily="Segoe UI" FontSize="11" FontWeight="SemiBold" Foreground="#9AA6B8"/>
        <TextBlock x:Name="CpuValue" Text="--" HorizontalAlignment="Right"
                   FontFamily="Consolas" FontSize="12" FontWeight="Bold" Foreground="#E9EEF6"/>
      </Grid>
      <Grid x:Name="CpuTrack" Height="6" Margin="0,5,0,11">
        <Border CornerRadius="3" Background="#1FFFFFFF"/>
        <Border x:Name="CpuBar" Width="0" CornerRadius="3" HorizontalAlignment="Left" Background="#4ADE80"/>
      </Grid>

      <!-- RAM -->
      <Grid>
        <TextBlock Text="RAM" FontFamily="Segoe UI" FontSize="11" FontWeight="SemiBold" Foreground="#9AA6B8"/>
        <TextBlock x:Name="RamValue" Text="--" HorizontalAlignment="Right"
                   FontFamily="Consolas" FontSize="12" FontWeight="Bold" Foreground="#E9EEF6"/>
      </Grid>
      <Grid x:Name="RamTrack" Height="6" Margin="0,5,0,11">
        <Border CornerRadius="3" Background="#1FFFFFFF"/>
        <Border x:Name="RamBar" Width="0" CornerRadius="3" HorizontalAlignment="Left" Background="#38BDF8"/>
      </Grid>

      <!-- Disk -->
      <Grid>
        <TextBlock x:Name="DiskLabel" Text="DISK" FontFamily="Segoe UI" FontSize="11" FontWeight="SemiBold" Foreground="#9AA6B8"/>
        <TextBlock x:Name="DiskValue" Text="--" HorizontalAlignment="Right"
                   FontFamily="Consolas" FontSize="12" FontWeight="Bold" Foreground="#E9EEF6"/>
      </Grid>
      <Grid x:Name="DiskTrack" Height="6" Margin="0,5,0,0">
        <Border CornerRadius="3" Background="#1FFFFFFF"/>
        <Border x:Name="DiskBar" Width="0" CornerRadius="3" HorizontalAlignment="Left" Background="#A78BFA"/>
      </Grid>

      <!-- Power -->
      <StackPanel x:Name="PowerRow" Margin="0,11,0,0"
                  ToolTip="On battery: measured drain in watts. On AC this laptop has no wall-power sensor, so the ~ value is estimated from CPU load.">
        <Grid>
          <TextBlock Text="POWER" FontFamily="Segoe UI" FontSize="11" FontWeight="SemiBold" Foreground="#9AA6B8"/>
          <TextBlock x:Name="PowerValue" Text="--" HorizontalAlignment="Right"
                     FontFamily="Consolas" FontSize="12" FontWeight="Bold" Foreground="#E9EEF6"/>
        </Grid>
        <Grid x:Name="PowerTrack" Height="6" Margin="0,5,0,0">
          <Border CornerRadius="3" Background="#1FFFFFFF"/>
          <Border x:Name="PowerBar" Width="0" CornerRadius="3" HorizontalAlignment="Left" Background="#34D399"/>
        </Grid>
      </StackPanel>

    </StackPanel>
    </StackPanel>

    <!-- compact single-line view -->
    <StackPanel x:Name="CompactPanel" Orientation="Horizontal" Margin="14,8,12,8" VerticalAlignment="Center">
      <Ellipse Width="6" Height="6" Fill="#4ADE80" VerticalAlignment="Center" Margin="0,0,9,0"/>
      <TextBlock FontFamily="Consolas" FontSize="11.5" VerticalAlignment="Center">
        <Run Text="CPU " Foreground="#7C8799"/><Run x:Name="MiniCpu" Text="0%" Foreground="#E9EEF6"/>
        <Run Text="  RAM " Foreground="#7C8799"/><Run x:Name="MiniRam" Text="0%" Foreground="#E9EEF6"/>
        <Run Text="  SSD " Foreground="#7C8799"/><Run x:Name="MiniSsd" Text="0%" Foreground="#E9EEF6"/>
        <Run x:Name="MiniPwrLbl" Text="  PWR " Foreground="#7C8799"/><Run x:Name="MiniPwr" Text="--" Foreground="#E9EEF6"/>
      </TextBlock>
      <TextBlock Text="&#x25BE;" FontFamily="Segoe UI" FontSize="8" Foreground="#5C6779"
                 VerticalAlignment="Center" Margin="9,0,0,1"/>
    </StackPanel>
    </StackPanel>
  </Border>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader ([xml]$xaml)
$window = [Windows.Markup.XamlReader]::Load($reader)

$script:Root      = $window.FindName('Root')
$script:CloseBtn  = $window.FindName('CloseBtn')
$script:CpuValue  = $window.FindName('CpuValue')
$script:RamValue  = $window.FindName('RamValue')
$script:DiskValue = $window.FindName('DiskValue')
$script:DiskLabel = $window.FindName('DiskLabel')
$script:CpuTrack  = $window.FindName('CpuTrack')
$script:RamTrack  = $window.FindName('RamTrack')
$script:DiskTrack = $window.FindName('DiskTrack')
$script:CpuBar    = $window.FindName('CpuBar')
$script:RamBar    = $window.FindName('RamBar')
$script:DiskBar   = $window.FindName('DiskBar')
$script:PowerRow   = $window.FindName('PowerRow')
$script:PowerValue = $window.FindName('PowerValue')
$script:PowerTrack = $window.FindName('PowerTrack')
$script:PowerBar   = $window.FindName('PowerBar')
$script:ExpandedPanel = $window.FindName('ExpandedPanel')
$script:CompactPanel  = $window.FindName('CompactPanel')
$script:MiniCpu    = $window.FindName('MiniCpu')
$script:MiniRam    = $window.FindName('MiniRam')
$script:MiniSsd    = $window.FindName('MiniSsd')
$script:MiniPwrLbl = $window.FindName('MiniPwrLbl')
$script:MiniPwr    = $window.FindName('MiniPwr')
$script:Expanded   = [bool]$script:Settings['Expanded']

$window.Opacity = [double]$script:Settings.Opacity

# ---------------------------------------------------------------------------
#  Counters (created once, sampled every second)
# ---------------------------------------------------------------------------
$script:CpuCounter = $null
try {
    $script:CpuCounter = New-Object System.Diagnostics.PerformanceCounter('Processor', '% Processor Time', '_Total')
    [void]$script:CpuCounter.NextValue()
} catch { $script:CpuCounter = $null }

$script:MemCounter = $null
try {
    $script:MemCounter = New-Object System.Diagnostics.PerformanceCounter('Memory', 'Available MBytes')
    [void]$script:MemCounter.NextValue()
} catch { $script:MemCounter = $null }

$script:TotalRamBytes = 0
try { $script:TotalRamBytes = [double](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory } catch { }

# CPU class -> rough sustained package power limit (used for the watt estimate)
$script:CpuPl1 = 15
try {
    $cpuName = [string](Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1).Name
    if     ($cpuName -match '(?i)\d(HX|HK|HS|H)\b') { $script:CpuPl1 = 45 }
    elseif ($cpuName -match '(?i)\dP\b')            { $script:CpuPl1 = 28 }
    elseif ($cpuName -match '(?i)\dY\b')            { $script:CpuPl1 = 7 }
    elseif ($cpuName -match '(?i)\dU\b')            { $script:CpuPl1 = 15 }
} catch { }

$script:SysDrive = $null
try {
    $script:SysDrive = New-Object System.IO.DriveInfo($env:SystemDrive)
} catch {
    $script:SysDrive = [System.IO.DriveInfo]::GetDrives() | Where-Object { $_.Name -like 'C:*' } | Select-Object -First 1
}

# Some machines expose a real total-power meter (rare). Use it when it reports something.
$script:PowerCounter = $null
try {
    $pc = New-Object System.Diagnostics.PerformanceCounter('Power Meter', 'Power', '_Total')
    [void]$pc.NextValue()
    Start-Sleep -Milliseconds 350
    if ([double]$pc.NextValue() -gt 0.5) { $script:PowerCounter = $pc } else { $pc.Dispose() }
} catch { $script:PowerCounter = $null }

# SSD / HDD label for the disk row
$media = 'DISK'
try {
    $disks = Get-PhysicalDisk -ErrorAction Stop
    if ($disks | Where-Object { $_.MediaType -eq 'SSD' } | Select-Object -First 1) { $media = 'SSD' }
    elseif ($disks | Where-Object { $_.MediaType -eq 'HDD' } | Select-Object -First 1) { $media = 'HDD' }
} catch { }
$script:DiskLabel.Text = $media

# ---------------------------------------------------------------------------
#  Live values
# ---------------------------------------------------------------------------
function Set-Bar($track, $bar, [double]$pct, [string]$accent) {
    if ($pct -lt 0) { $pct = 0 } elseif ($pct -gt 100) { $pct = 100 }

    $w = 0
    if ($track.ActualWidth -gt 0) { $w = $track.ActualWidth * $pct / 100 }
    if ($pct -gt 0 -and $w -lt 3) { $w = 3 }
    $bar.Width = $w

    $color = $accent
    if ($pct -ge 90) { $color = '#F87171' }
    elseif ($pct -ge 70) { $color = '#FBBF24' }
    $bar.Background = Get-Brush $color
}

function Get-CpuPercent {
    if ($script:CpuCounter) {
        try { return [double]$script:CpuCounter.NextValue() } catch { }
    }
    try {
        return [double](Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor `
                          -Filter "Name='_Total'" -ErrorAction Stop).PercentProcessorTime
    } catch { return 0 }
}

function Get-AvailableMB {
    if ($script:MemCounter) {
        try { return [double]$script:MemCounter.NextValue() } catch { }
    }
    try {
        return [double](Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).FreePhysicalMemory / 1KB
    } catch { return 0 }
}

function Update-Metrics {
    # --- CPU ---
    $cpu = Get-CpuPercent
    if ($cpu -lt 0) { $cpu = 0 } elseif ($cpu -gt 100) { $cpu = 100 }
    $script:CpuValue.Text = '{0:0}%' -f $cpu
    $script:CpuPct = $cpu
    Set-Bar $script:CpuTrack $script:CpuBar $cpu '#4ADE80'

    # --- RAM ---
    $totalGB = $script:TotalRamBytes / 1GB
    $availGB = (Get-AvailableMB) / 1024
    $usedGB  = $totalGB - $availGB
    if ($usedGB -lt 0) { $usedGB = 0 }
    $ramPct = 0
    if ($totalGB -gt 0) { $ramPct = ($usedGB / $totalGB) * 100 }
    $script:RamValue.Text = ('{0:0.0} / {1:0.0} GB  ' + [string][char]0x00B7 + '  {2:0}%') -f $usedGB, $totalGB, $ramPct
    Set-Bar $script:RamTrack $script:RamBar $ramPct '#38BDF8'

    # --- Disk ---
    $dPct = 0
    if ($script:SysDrive) {
        try {
            $dTotal = $script:SysDrive.TotalSize / 1GB
            $dFree  = $script:SysDrive.AvailableFreeSpace / 1GB
            $dUsed  = $dTotal - $dFree
            if ($dTotal -gt 0) { $dPct = ($dUsed / $dTotal) * 100 }
            $script:DiskValue.Text = ('{0:0} / {1:0} GB  ' + [string][char]0x00B7 + '  {2:0}%') -f $dUsed, $dTotal, $dPct
            Set-Bar $script:DiskTrack $script:DiskBar $dPct '#A78BFA'
        } catch {
            $script:DiskValue.Text = 'n/a'
        }
    }

    # --- Power (battery data is slower to query, refresh every 10 s) ---
    $script:Tick++
    if ($script:Tick % 10 -eq 0) { Update-BatteryInfo }
    Update-PowerRow

    # --- compact one-line view ---
    $script:MiniCpu.Text = ('{0:0}%' -f $cpu)
    $script:MiniRam.Text = ('{0:0}%' -f $ramPct)
    $script:MiniSsd.Text = ('{0:0}%' -f $dPct)
    Set-MiniColor $script:MiniCpu $cpu
    Set-MiniColor $script:MiniRam $ramPct
    Set-MiniColor $script:MiniSsd $dPct
}

# ---------------------------------------------------------------------------
#  Power / battery
# ---------------------------------------------------------------------------
$script:HasBattery   = $false
$script:BatteryPct   = $null
$script:BatteryOnAC  = $true
$script:BatteryWatts = $null
$script:ShowPower    = $false
$script:Tick         = 0
$script:CpuPct       = 0

# Rough total system draw, in watts, from CPU load. Only used when Windows
# cannot measure the real thing (no battery discharge / no power meter).
function Get-EstimatedWatts([double]$cpuPct) {
    $load = $cpuPct / 100
    if ($load -lt 0) { $load = 0 } elseif ($load -gt 1) { $load = 1 }
    $factor = 2.0
    if ($script:CpuPl1 -ge 28) { $factor = 1.5 }
    return 6.5 + [math]::Pow($load, 1.15) * ($script:CpuPl1 * $factor)
}

function Update-BatteryInfo {
    $bs = $null
    $wb = $null
    try { $bs = Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus -ErrorAction Stop | Select-Object -First 1 } catch { }
    try { $wb = Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop | Select-Object -First 1 } catch { }

    if (-not $bs -and -not $wb) { $script:HasBattery = $false; return }
    $script:HasBattery = $true

    if ($wb -and $null -ne $wb.EstimatedChargeRemaining) {
        $script:BatteryPct = [int]$wb.EstimatedChargeRemaining
    }

    $script:BatteryOnAC  = $true
    $script:BatteryWatts = $null
    if ($bs) {
        $script:BatteryOnAC = [bool]$bs.PowerOnline
        if ($null -ne $bs.DischargeRate -and [double]$bs.DischargeRate -gt 0) {
            $script:BatteryWatts = [double]$bs.DischargeRate / 1000
            $script:BatteryOnAC  = $false
        } elseif ($null -ne $bs.ChargeRate -and [double]$bs.ChargeRate -gt 0) {
            $script:BatteryWatts = [double]$bs.ChargeRate / 1000
        }
    }
}

function Update-PowerRow {
    if (-not $script:ShowPower) { return }

    $dot = [string][char]0x00B7
    $approx = [string][char]0x2248
    $mini = '--'

    if ($script:PowerCounter) {
        # Real hardware power meter
        $w = 0.0
        try { $w = [double]$script:PowerCounter.NextValue() } catch { }
        if ($w -lt 0) { $w = 0 }
        $script:PowerValue.Text = ('{0:0.0} W' -f $w)
        $mini = '{0:0.0}W' -f $w
    }
    elseif ((-not $script:BatteryOnAC) -and ($null -ne $script:BatteryWatts)) {
        # Real measured battery drain (unplugged)
        $txt = '{0:0.0} W' -f $script:BatteryWatts
        if ($null -ne $script:BatteryPct) { $txt += ('  ' + $dot + '  {0}%' -f $script:BatteryPct) }
        $script:PowerValue.Text = $txt
        $mini = '{0:0.0}W' -f $script:BatteryWatts
    }
    else {
        # Estimated from CPU load (AC / no sensor)
        $est = Get-EstimatedWatts $script:CpuPct
        if ($script:BatteryOnAC) {
            $script:PowerValue.Text = ('AC  ' + $dot + '  ' + $approx + '{0:0.0} W' -f $est)
        } else {
            $txt = $approx + ('{0:0.0} W' -f $est)
            if ($null -ne $script:BatteryPct) { $txt += ('  ' + $dot + '  {0}%' -f $script:BatteryPct) }
            $script:PowerValue.Text = $txt
        }
        $mini = $approx + ('{0:0.0}W' -f $est)
    }

    $script:MiniPwr.Text = $mini

    # Battery level bar (only when a battery percentage is known)
    if ($null -ne $script:BatteryPct -and $script:PowerTrack.Visibility -eq 'Visible') {
        $pct = [double]$script:BatteryPct
        if ($pct -lt 0) { $pct = 0 } elseif ($pct -gt 100) { $pct = 100 }
        $w = 0
        if ($script:PowerTrack.ActualWidth -gt 0) { $w = $script:PowerTrack.ActualWidth * $pct / 100 }
        if ($pct -gt 0 -and $w -lt 3) { $w = 3 }
        $script:PowerBar.Width = $w

        $color = '#34D399'
        if ($pct -le 20) { $color = '#F87171' } elseif ($pct -le 45) { $color = '#FBBF24' }
        $script:PowerBar.Background = Get-Brush $color
    }
}

# Decide once whether the power row makes sense on this machine
Update-BatteryInfo
$script:ShowPower = ($script:HasBattery -or ($null -ne $script:PowerCounter))
if (-not $script:ShowPower) {
    $script:PowerRow.Visibility = 'Collapsed'
    $script:MiniPwrLbl.Text = ''
    $script:MiniPwr.Text = ''
} elseif ($null -eq $script:BatteryPct) {
    $script:PowerTrack.Visibility = 'Collapsed'
}

# ---------------------------------------------------------------------------
#  Placement
# ---------------------------------------------------------------------------
function Set-Corner([string]$corner) {
    $wa = [System.Windows.SystemParameters]::WorkArea
    $side = 18
    $topM = 8
    $w  = $window.ActualWidth
    $h  = $window.ActualHeight
    if ($w -le 0 -or $h -le 0) { $w = 282; $h = 150 }

    switch ($corner) {
        'TopCenter'   { $window.Left = $wa.Left + (($wa.Width - $w) / 2); $window.Top = $wa.Top + $topM }
        'TopLeft'     { $window.Left = $wa.Left + $side;                     $window.Top = $wa.Top + $side }
        'TopRight'    { $window.Left = $wa.Right - $w - $side;               $window.Top = $wa.Top + $side }
        'BottomLeft'  { $window.Left = $wa.Left + $side;                     $window.Top = $wa.Bottom - $h - $side }
        default       { $window.Left = $wa.Right - $w - $side;               $window.Top = $wa.Bottom - $h - $side }
    }
    $script:Settings['Corner'] = $corner
}

function Snap-NearestCorner {
    $wa = [System.Windows.SystemParameters]::WorkArea
    $cx = $window.Left + ($window.ActualWidth / 2)
    $cy = $window.Top + ($window.ActualHeight / 2)
    $midX = $wa.Left + ($wa.Width / 2)
    $isTop = $cy -lt ($wa.Top + $wa.Height / 2)

    if ($isTop) {
        if ([math]::Abs($cx - $midX) -lt ($wa.Width / 4)) { $corner = 'TopCenter' }
        elseif ($cx -lt $midX) { $corner = 'TopLeft' }
        else { $corner = 'TopRight' }
    }
    else {
        if ($cx -lt $midX) { $corner = 'BottomLeft' } else { $corner = 'BottomRight' }
    }

    Set-Corner $corner
    Save-Settings
    if ($script:PosItems) {
        foreach ($mi in $script:PosItems) { $mi.IsChecked = ($mi.Tag -eq $corner) }
    }
}

# Expand the full panel, or shrink back to the single compact line.
function Set-Expanded([bool]$on) {
    $script:Expanded = $on
    if ($on) {
        $script:CompactPanel.Visibility  = 'Collapsed'
        $script:ExpandedPanel.Visibility = 'Visible'
    } else {
        $script:ExpandedPanel.Visibility = 'Collapsed'
        $script:CompactPanel.Visibility  = 'Visible'
    }
    # Window is SizeToContent: force re-measure, then re-anchor to the same corner
    try { $window.UpdateLayout() } catch { }
    Set-Corner ([string]$script:Settings['Corner'])
    $script:Settings['Expanded'] = $on
    Save-Settings
}

# ---------------------------------------------------------------------------
#  Autostart
# ---------------------------------------------------------------------------
function Set-Autostart([bool]$enable) {
    if ($enable) {
        $sh = New-Object -ComObject WScript.Shell
        $sc = $sh.CreateShortcut($script:StartupLnk)
        if (Test-Path -LiteralPath $script:LauncherPath) {
            $sc.TargetPath = $script:LauncherPath
            $sc.Arguments = ''
        } else {
            $sc.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            $sc.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $script:AppDir 'SystemMonitor.ps1') + '"'
        }
        $sc.WorkingDirectory = $script:AppDir
        $sc.WindowStyle = 7
        $sc.Description = 'System Monitor desktop widget'
        $sc.Save()
    } elseif (Test-Path -LiteralPath $script:StartupLnk) {
        Remove-Item -LiteralPath $script:StartupLnk -Force
    }
}

# ---------------------------------------------------------------------------
#  Context menu
# ---------------------------------------------------------------------------
$menu = New-Object System.Windows.Controls.ContextMenu
$menu.FontFamily = 'Segoe UI'
$menu.FontSize = 12

$posMenu = New-Object System.Windows.Controls.MenuItem
$posMenu.Header = 'Position'
$script:PosItems = @()
foreach ($c in @(
        @{ Key = 'TopCenter';   Text = 'Top Center (Island)' },
        @{ Key = 'TopLeft';     Text = 'Top Left' },
        @{ Key = 'TopRight';    Text = 'Top Right' },
        @{ Key = 'BottomLeft';  Text = 'Bottom Left' },
        @{ Key = 'BottomRight'; Text = 'Bottom Right' })) {

    $mi = New-Object System.Windows.Controls.MenuItem
    $mi.Header = $c.Text
    $mi.IsCheckable = $true
    $mi.Tag = $c.Key
    $mi.IsChecked = ($script:Settings.Corner -eq $c.Key)
    $mi.Add_Click({
        Set-Corner ([string]$this.Tag)
        foreach ($sib in $script:PosItems) { $sib.IsChecked = ($sib.Tag -eq $script:Settings.Corner) }
        Save-Settings
    })
    [void]$posMenu.Items.Add($mi)
    $script:PosItems += $mi
}
[void]$menu.Items.Add($posMenu)

$opacityMenu = New-Object System.Windows.Controls.MenuItem
$opacityMenu.Header = 'Opacity'
foreach ($v in @(1.0, 0.9, 0.8, 0.7, 0.6)) {
    $mi = New-Object System.Windows.Controls.MenuItem
    $mi.Header = ('{0:0}%' -f ($v * 100))
    $mi.IsCheckable = $true
    $mi.Tag = $v
    $mi.IsChecked = ([math]::Abs([double]$script:Settings.Opacity - $v) -lt 0.01)
    $mi.Add_Click({
        $script:Settings.Opacity = [double]$this.Tag
        $window.Opacity = [double]$this.Tag
        foreach ($sib in $opacityMenu.Items) { $sib.IsChecked = ([math]::Abs([double]$sib.Tag - [double]$this.Tag) -lt 0.01) }
        Save-Settings
    })
    [void]$opacityMenu.Items.Add($mi)
}
[void]$menu.Items.Add($opacityMenu)

[void]$menu.Items.Add((New-Object System.Windows.Controls.Separator))

$autoItem = New-Object System.Windows.Controls.MenuItem
$autoItem.Header = 'Start with Windows'
$autoItem.IsCheckable = $true
$autoItem.IsChecked = (Test-Path -LiteralPath $script:StartupLnk)
$autoItem.Add_Click({
    try { Set-Autostart ([bool]$this.IsChecked) } catch { }
    $this.IsChecked = (Test-Path -LiteralPath $script:StartupLnk)
})
[void]$menu.Items.Add($autoItem)

[void]$menu.Items.Add((New-Object System.Windows.Controls.Separator))

$exitItem = New-Object System.Windows.Controls.MenuItem
$exitItem.Header = 'Exit'
$exitItem.Add_Click({ $window.Close() })
[void]$menu.Items.Add($exitItem)

$script:Root.ContextMenu = $menu

# ---------------------------------------------------------------------------
#  Interaction
# ---------------------------------------------------------------------------
# Click = expand / collapse, drag = move the widget
$script:LastClick = [DateTime]::MinValue
$script:Root.Add_MouseLeftButtonDown({
    $startX = [System.Windows.Forms.Cursor]::Position.X
    $startY = [System.Windows.Forms.Cursor]::Position.Y
    try { $window.DragMove() } catch { }
    $dx = [math]::Abs([System.Windows.Forms.Cursor]::Position.X - $startX)
    $dy = [math]::Abs([System.Windows.Forms.Cursor]::Position.Y - $startY)

    if ($dx -lt 5 -and $dy -lt 5) {
        # a real click (not a drag)
        $now = [DateTime]::UtcNow
        if (($now - $script:LastClick).TotalMilliseconds -gt 250) {
            $script:LastClick = $now
            Set-Expanded (-not $script:Expanded)
        }
    } else {
        Snap-NearestCorner
    }
})
$script:CloseBtn.Add_Click({ $window.Close() })

$window.Add_ContentRendered({
    Set-Expanded ([bool]$script:Settings['Expanded'])
    Update-Metrics
})

$window.Add_Closing({
    Save-Settings
    try { $script:CpuCounter.Dispose() } catch { }
    try { $script:MemCounter.Dispose() } catch { }
})

# ---------------------------------------------------------------------------
#  Timer
# ---------------------------------------------------------------------------
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(1)
$timer.Add_Tick({ Update-Metrics })

if ($SelfTest) {
    # Render both modes once and report their sizes, then quit
    $window.Show()
    Set-Expanded $true
    $window.UpdateLayout()
    Write-Host ('expanded : {0:0} x {1:0}' -f $window.ActualWidth, $window.ActualHeight)
    Update-Metrics
    Write-Host ('  CPU : ' + $script:CpuValue.Text)
    Write-Host ('  RAM : ' + $script:RamValue.Text)
    Write-Host ('  ' + $media + ' : ' + $script:DiskValue.Text)
    Write-Host ('  PWR : ' + $script:PowerValue.Text + '   (battery: ' + $script:HasBattery + ', meter: ' + ($null -ne $script:PowerCounter) + ')')

    Set-Expanded $false
    $window.UpdateLayout()
    Write-Host ('compact  : {0:0} x {1:0}' -f $window.ActualWidth, $window.ActualHeight)
    Write-Host ('  line: CPU ' + $script:MiniCpu.Text + '  RAM ' + $script:MiniRam.Text + '  SSD ' + $script:MiniSsd.Text + '  PWR ' + $script:MiniPwr.Text)

    $window.Close()
    exit 0
}

$timer.Start()
[void]$window.ShowDialog()

$timer.Stop()
$mutex.ReleaseMutex()
$mutex.Dispose()
