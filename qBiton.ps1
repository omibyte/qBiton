<#
.SYNOPSIS
    Automatically syncs ProtonVPN's forwarded port to qBittorrent on Windows.
.DESCRIPTION
  - Monitors ProtonVPN logs for port forwarding changes.
  - Silently updates qBittorrent.ini if qBittorrent is closed, or gracefully restarts it if open.
  - Runs in the Windows System Tray with color-coded status (Green = Active, Orange = Paused, Red = VPN Disconnected).
  - Universal adapter detection supports WireGuard, Stealth, OpenVPN (TAP), and Wintun protocols out of the box.
#>

# Enforce single instance using a global Mutex
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, "Global\qBiton_SingleInstance_Mutex", [ref]$createdNew)
if (-not $createdNew) {
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ============================================
# USER CONFIGURATION (Edit settings if needed)
# ============================================
$logDir  = "$env:LOCALAPPDATA\Proton\Proton VPN\Logs"
$qbitExe = "C:\Program Files\qBittorrent\qbittorrent.exe"
$iniPath = "$env:APPDATA\qBittorrent\qBittorrent.ini"
$autoUpdateOnStartup = 1    # 1 = Check GitHub for new releases on startup, 0 = Disabled
# ============================================
$githubRepo    = "omibyte/qBiton"
$scriptVersion = "1.0"
$checkInterval = 5000  # 5 seconds

# 1. Startup validation of required paths and qBittorrent config
$errors = @()

if (-not (Test-Path $logDir)) { 
    $errors += "ProtonVPN logs folder not found:`n  $logDir" 
}
if (-not (Test-Path $qbitExe)) { 
    $errors += "qBittorrent executable not found:`n  $qbitExe" 
}
if (-not (Test-Path $iniPath)) { 
    $errors += "qBittorrent configuration file not found:`n  $iniPath" 
} else {
    if (-not (Select-String -Path $iniPath -Pattern '^Session\\Port=\d+' -Quiet)) {
        $errors += "'Session\Port=' entry not found in qBittorrent.ini."
    }
}

if ($errors.Count -gt 0) {
    $message = "qBiton encountered an issue:`n`n" + ($errors -join "`n`n")
    [System.Windows.Forms.MessageBox]::Show($message, "Port Sync Error", "OK", "Warning") | Out-Null
    $mutex.ReleaseMutex()
    $mutex.Dispose()
    exit
}

# 2. Custom System Tray Icon Generator
function New-StatusIcon {
    param([System.Drawing.Color]$CircleColor)
    $size = 32
    $bmp = New-Object System.Drawing.Bitmap($size, $size)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $g.Clear([System.Drawing.Color]::Transparent)

    $brush = New-Object System.Drawing.SolidBrush($CircleColor)
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 2.0)
    
    $g.FillEllipse($brush, 1, 1, 29.5, 29.5)
    $g.DrawEllipse($pen, 1, 1, 29.5, 29.5)
    
    # Auto-centered "S"
    $font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
    $whiteBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
    $sf = New-Object System.Drawing.StringFormat
    $sf.Alignment = [System.Drawing.StringAlignment]::Center
    $sf.LineAlignment = [System.Drawing.StringAlignment]::Center

    $rect = New-Object System.Drawing.RectangleF(0, 1, $size, $size)
    $g.DrawString("S", $font, $whiteBrush, $rect, $sf)

    $icon = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
    $g.Dispose()
    return $icon
}

$iconActive = New-StatusIcon -CircleColor ([System.Drawing.Color]::FromArgb(46, 204, 113))  # Green
$iconPaused = New-StatusIcon -CircleColor ([System.Drawing.Color]::FromArgb(243, 156, 18))  # Orange
$iconError  = New-StatusIcon -CircleColor ([System.Drawing.Color]::FromArgb(231, 76, 60))   # Red

# 3. System Tray Icon & Right-Click Context Menu
[System.Windows.Forms.Application]::EnableVisualStyles()
$script:isPaused = $false

$notifyIcon = New-Object System.Windows.Forms.NotifyIcon
$notifyIcon.Icon = $iconActive
$notifyIcon.Text = "qBiton: Starting..."
$notifyIcon.Visible = $true

$contextMenu = New-Object System.Windows.Forms.ContextMenuStrip
$contextMenu.ShowImageMargin = $false  # Prevents awkward left padding/resizing

$statusItem = New-Object System.Windows.Forms.ToolStripMenuItem
$statusItem.Text = "Port: Waiting..."
$statusItem.Enabled = $false

$pauseItem = New-Object System.Windows.Forms.ToolStripMenuItem
$pauseItem.Text = "Pause Sync"

$exitItem = New-Object System.Windows.Forms.ToolStripMenuItem
$exitItem.Text = "Exit"

$contextMenu.Items.AddRange(@(
    $statusItem, 
    (New-Object System.Windows.Forms.ToolStripSeparator), 
    $pauseItem, 
    $exitItem
))
$notifyIcon.ContextMenuStrip = $contextMenu

# Pause / Resume handler (Right-click menu only)
$pauseItem.Add_Click({
    $script:isPaused = -not $script:isPaused
    if ($script:isPaused) {
        $pauseItem.Text = "Resume Sync"
        $notifyIcon.Icon = $iconPaused
        $notifyIcon.Text = "qBiton: PAUSED"
    } else {
        $pauseItem.Text = "Pause Sync"
        $notifyIcon.Icon = $iconActive
        $notifyIcon.Text = "qBiton: Active"
    }
})

# Clean Exit handler
$exitItem.Add_Click({
    $timer.Stop()
    $notifyIcon.Visible = $false
    $notifyIcon.Dispose()
    $mutex.ReleaseMutex()
    $mutex.Dispose()
    [System.Windows.Forms.Application]::Exit()
})

# 4. Monitoring State Variables
$script:lastPort = ""
$script:logWarned = $false
$script:trackedLogPath = ""
$script:startTime = Get-Date

# 5. Non-Blocking Timer Loop
$checkPort = {
    if ($script:isPaused) { return }
    [System.Windows.Forms.Application]::DoEvents()

    # Fast native .NET check: ProtonVPN process running AND a valid VPN tunnel adapter is Up
    $vpnApp = Get-Process -Name "*ProtonVPN*" -ErrorAction SilentlyContinue
    $vpnAdapter = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
        ($_.OperationalStatus -eq "Up") -and (
            $_.Name -like "*Proton*" -or 
            $_.Description -like "*Proton*" -or 
            $_.Description -like "*WireGuard*" -or 
            $_.Description -like "*Wintun*"
        )
    }

    if (-not $vpnApp -or -not $vpnAdapter) {
        $notifyIcon.Icon = $iconError
        $notifyIcon.Text = "qBiton: VPN Disconnected"
        $statusItem.Text = "Port: Disconnected"
        $script:startTime = Get-Date
        return
    } else {
        $notifyIcon.Icon = $iconActive
    }

    # Parse latest ProtonVPN client log for forwarded port
    $latestLog = Get-ChildItem -Path $logDir -Filter "client-logs*.txt" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($latestLog) {
        if ($latestLog.FullName -ne $script:trackedLogPath) {
            $script:trackedLogPath = $latestLog.FullName
            $script:startTime = Get-Date
        }

        # Read only the last 100 lines to keep the UI completely snappy and prevent hanging
        $portLine = Get-Content -Path $latestLog.FullName -Tail 100 -ErrorAction SilentlyContinue | Select-String -Pattern "Port pair \d+->(\d+)" | Select-Object -Last 1
        if ($portLine) {
            $currentPort = $portLine.Matches[0].Groups[1].Value
            $statusItem.Text = "Port: $currentPort"
            $notifyIcon.Text = "qBiton: $currentPort"

            if ($currentPort -ne $script:lastPort) {
                $iniContent = Get-Content -Path $iniPath
                $savedPortMatch = $iniContent | Select-String -Pattern '^Session\\Port=(\d+)' | Select-Object -First 1
                $savedPort = if ($savedPortMatch) { $savedPortMatch.Matches[0].Groups[1].Value } else { "" }

                # Only update and restart if qBittorrent.ini does NOT already have this port
                if ($savedPort -ne $currentPort) {
                    $timer.Stop()

                    $proc = Get-Process -Name "qbittorrent" -ErrorAction SilentlyContinue
                    $wasRunning = $null -ne $proc

                    if ($wasRunning) {
                        Start-Process -FilePath "taskkill.exe" -ArgumentList "/IM qbittorrent.exe" -WindowStyle Hidden -Wait
                        $proc | Wait-Process -Timeout 20 -ErrorAction SilentlyContinue
                        
                        if (Get-Process -Name "qbittorrent" -ErrorAction SilentlyContinue) {
                            Stop-Process -Name "qbittorrent" -Force -ErrorAction SilentlyContinue
                            Start-Sleep -Seconds 2
                        }
                    }

                    # Update port in qBittorrent.ini
                    $iniContent = $iniContent -replace 'Session\\Port=\d+', "Session\Port=$currentPort"
                    Set-Content -Path $iniPath -Value $iniContent -Encoding UTF8                

                    # Relaunch qBittorrent only if it was open before the port change
                    if ($wasRunning) {
                        Start-Process -FilePath $qbitExe -WindowStyle Normal
                    }

                    $timer.Start()
                }

                # Show 4-second tray notification on startup and on every port change
                $notifyIcon.BalloonTipTitle = "qBiton"
                $notifyIcon.BalloonTipText = "Port: $currentPort"
                $notifyIcon.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Info
                $notifyIcon.ShowBalloonTip(4000)

                $script:lastPort = $currentPort
            }

        } elseif (-not $script:logWarned -and ((Get-Date) - $script:startTime).TotalSeconds -gt 60) {
            $script:logWarned = $true
            [System.Windows.Forms.MessageBox]::Show(
                "No 'Port pair' entry found in ProtonVPN logs after 60 seconds.`n`nVerify that Port Forwarding is enabled and you are connected to a P2P server.",
                "Missing Port Number",
                "OK",
                "Warning"
            ) | Out-Null
        }
    }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = $checkInterval
$timer.Add_Tick($checkPort)

# Silent GitHub Release Check
function Test-GitHubUpdate {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $headers = @{ "User-Agent" = "qBiton-Updater" }
        $apiUrl = "https://api.github.com/repos/" + $githubRepo + "/releases/latest"
        $release = Invoke-RestMethod -Uri $apiUrl -Headers $headers -TimeoutSec 5 -ErrorAction Stop
        
        $latestTag = $release.tag_name -replace '^v', ''
        if ([version]$latestTag -gt [version]$scriptVersion) {
            $choice = [System.Windows.Forms.MessageBox]::Show(
                "A new version of qBiton is available!`n`nCurrent: v$scriptVersion`nLatest: v$latestTag`n`nOpen the GitHub release page to download?",
                "qBiton Update Available",
                "YesNo",
                "Information"
            )
            if ($choice -eq "Yes") {
                Start-Process $release.html_url
            }
        }
    } catch {
        # Silently ignore network errors, offline states, or missing releases
    }
}

# 6. Run initial check immediately, optionally check for updates, and keep tray application running
& $checkPort
if ($autoUpdateOnStartup -eq 1) {
    Test-GitHubUpdate
}
$timer.Start()
[System.Windows.Forms.Application]::Run()