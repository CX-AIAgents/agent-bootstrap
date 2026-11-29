#Requires -Version 5.1
<#
.SYNOPSIS
  Scheduled wrapper for `mise run global:update-tools` on Windows desktop.
.DESCRIPTION
  Runs minimized in standalone conhost.exe + Windows PowerShell 5.1 so neither
  ELYTerminal nor Scoop's pwsh.exe is locked during updates. Guards against
  duplicate concurrent or same-day runs, writes plain-text logs with 14-day
  retention, and notifies + pauses on failure.
#>
param(
  [switch]$Force
)

$ErrorActionPreference = 'Stop'

# Minimize the standalone console window without stealing focus and enable ANSI VT colors.
function Initialize-ConsoleWindow {
  try {
    Add-Type -Name ConsoleWin -Namespace MiseBootstrap -MemberDefinition @'
      [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
      [DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int nStdHandle);
      [DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
      [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
      [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
'@ -ErrorAction Stop
    $hwnd = [MiseBootstrap.ConsoleWin]::GetConsoleWindow()
    if ($hwnd -ne [IntPtr]::Zero) {
      # 7 = SW_SHOWMINNOACTIVE (display minimized on taskbar, keep current foreground window active)
      [void][MiseBootstrap.ConsoleWin]::ShowWindow($hwnd, 7)
    }
    $stdOut = [MiseBootstrap.ConsoleWin]::GetStdHandle(-11)
    $mode = [uint32]0
    if ([MiseBootstrap.ConsoleWin]::GetConsoleMode($stdOut, [ref]$mode)) {
      # 0x0004 = ENABLE_VIRTUAL_TERMINAL_PROCESSING
      [void][MiseBootstrap.ConsoleWin]::SetConsoleMode($stdOut, ($mode -bor 0x0004))
    }
  } catch {
    Write-Warning "Could not initialize console window: $($_.Exception.Message)"
  }
}

# Delete log files older than RetentionDays.
function Remove-StaleLogs([string]$Directory, [int]$RetentionDays) {
  $cutoff = (Get-Date).AddDays(-$RetentionDays)
  Get-ChildItem -LiteralPath $Directory -Filter 'update-*.log' -File -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -lt $cutoff } |
    Remove-Item -Force -ErrorAction SilentlyContinue
}

# Return true if last-success.txt records a completion from the current local calendar day.
function Test-SucceededToday([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
    return $false
  }
  try {
    $raw = (Get-Content -LiteralPath $Path -Raw).Trim()
    $ts = [datetimeoffset]::Parse(
      $raw,
      [System.Globalization.CultureInfo]::InvariantCulture,
      [System.Globalization.DateTimeStyles]::RoundtripKind
    )
    return ($ts.LocalDateTime.Date -eq (Get-Date).Date)
  } catch {
    return $false
  }
}

# Strip ANSI CSI/OSC escape sequences so saved log files stay clean plain text.
function ConvertTo-PlainLogLine([string]$Line) {
  $esc = [char]27
  $clean = [regex]::Replace($Line, "$esc\[[0-?]*[ -/]*[@-~]", '')
  return [regex]::Replace($clean, "$esc\][^\a]*?(\a|$esc\\)", '')
}

# Show a native Windows Toast notification when the scheduled update fails.
function Send-FailureToast([string]$Message, [string]$LogPath) {
  try {
    $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    $null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]

    $title = [System.Security.SecurityElement]::Escape('Mise Global Tools Update Failed')
    $body = [System.Security.SecurityElement]::Escape($Message)
    $logNote = [System.Security.SecurityElement]::Escape("Log: $LogPath")

    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $xml.LoadXml("<toast><visual><binding template=`"ToastGeneric`"><text>$title</text><text>$body</text><text>$logNote</text></binding></visual></toast>")

    $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
    $toast = [Windows.UI.Notifications.ToastNotification]::new($xml)
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show($toast)
  } catch {
    Write-Warning "Could not send failure toast notification: $($_.Exception.Message)"
  }
}

# Run `mise run global:update-tools` from $HOME while streaming to both console and log file.
function Invoke-LoggedMiseUpdate([string]$MiseBin, [string]$LogPath) {
  $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
  $writer = [System.IO.StreamWriter]::new($LogPath, $true, $utf8NoBom)
  $writer.AutoFlush = $true

  Push-Location -LiteralPath $HOME
  try {
    $env:CLICOLOR_FORCE = '1'
    & cmd.exe /d /c "(`"$MiseBin`" run global:update-tools) 2>&1" | ForEach-Object {
      $line = [string]$_
      Write-Host $line
      $writer.WriteLine((ConvertTo-PlainLogLine $line))
    }
    return $LASTEXITCODE
  } finally {
    Pop-Location
    $writer.Dispose()
  }
}

$Host.UI.RawUI.WindowTitle = 'Mise Global Tools Update'
Initialize-ConsoleWindow

$utf8 = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = $utf8
[Console]::OutputEncoding = $utf8
$OutputEncoding = $utf8

$stateDir = Join-Path $env:LOCALAPPDATA 'mise-update-tools'
$logDir = Join-Path $stateDir 'logs'
$lastSuccessFile = Join-Path $stateDir 'last-success.txt'
$logRetentionDays = 14
$logFile = $null

New-Item -ItemType Directory -Force -Path $logDir | Out-Null

$mutex = [System.Threading.Mutex]::new($false, 'Local\mise-global-update-tools-mutex')
$hasMutex = $false

try {
  $hasMutex = $mutex.WaitOne(0)
  if (-not $hasMutex) {
    Write-Host 'Another global:update-tools run is already active. Exiting.'
    exit 0
  }

  Remove-StaleLogs -Directory $logDir -RetentionDays $logRetentionDays

  if (-not $Force -and (Test-SucceededToday -Path $lastSuccessFile)) {
    $lastRun = (Get-Content -LiteralPath $lastSuccessFile -Raw).Trim()
    Write-Host "global:update-tools already succeeded today ($lastRun). Use -Force to run again." -ForegroundColor Green
    exit 0
  }

  $miseBin = (Get-Command mise.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
  $startedAt = Get-Date
  $logFile = Join-Path $logDir "update-$($startedAt.ToString('yyyy-MM-dd_HH-mm-ss')).log"

  $header = @(
    'Mise Global Tools Update Log'
    '============================'
    "Started: $($startedAt.ToString('o'))"
    "Mise:    $miseBin"
    "Machine: $env:COMPUTERNAME"
    "User:    $env:USERNAME"
    ''
  ) -join "`r`n"
  [System.IO.File]::WriteAllText($logFile, "$header`r`n", $utf8)

  Write-Host 'Running mise run global:update-tools...' -ForegroundColor Cyan
  Write-Host "Log file: $logFile`n"

  $exitCode = Invoke-LoggedMiseUpdate -MiseBin $miseBin -LogPath $logFile
  $finishedAt = Get-Date

  $footer = "`r`n============================`r`nFinished:  $($finishedAt.ToString('o'))`r`nExit code: $exitCode`r`n"
  [System.IO.File]::AppendAllText($logFile, $footer, $utf8)

  if ($exitCode -ne 0) {
    throw "mise run global:update-tools exited with code $exitCode."
  }

  [System.IO.File]::WriteAllText($lastSuccessFile, $finishedAt.ToString('o'), $utf8)
  Write-Host "`nglobal:update-tools completed successfully." -ForegroundColor Green
  exit 0
} catch {
  $errMsg = $_.Exception.Message
  if ($logFile -and (Test-Path -LiteralPath $logFile)) {
    [System.IO.File]::AppendAllText($logFile, "`r`nERROR: $errMsg`r`n", $utf8)
  }

  Write-Host "`nERROR: $errMsg" -ForegroundColor Red
  if ($logFile) {
    Write-Host "Log file: $logFile" -ForegroundColor Yellow
  }

  Send-FailureToast -Message $errMsg -LogPath $(if ($logFile) { $logFile } else { $logDir })
  try { [Console]::Beep(800, 400) } catch {}

  if ([Environment]::UserInteractive) {
    [void](Read-Host "`nPress Enter to close this window")
  }
  exit 1
} finally {
  if ($hasMutex) {
    [void]$mutex.ReleaseMutex()
  }
  $mutex.Dispose()
}
