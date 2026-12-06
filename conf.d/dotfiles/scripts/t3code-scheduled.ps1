#Requires -Version 5.1
<#
.SYNOPSIS
  Scheduled wrapper for `mise exec -- t3 serve --lan` on Windows.
.DESCRIPTION
  Designed to run under `conhost.exe --headless` from Windows Task Scheduler so
  no terminal window or taskbar button is opened. Guards against duplicate runs,
  discards stdout so pairing tokens/QR codes are never written to disk, writes
  stderr and lifecycle events to 14-day rotating logs, and tears down the child
  process tree cleanly when Task Scheduler stops the parent `conhost.exe`.
#>
param(
  [int]$Port = 3773
)

$ErrorActionPreference = 'Stop'

# Delete log files older than RetentionDays.
function Remove-StaleLogs([string]$Directory, [int]$RetentionDays) {
  $cutoff = (Get-Date).AddDays(-$RetentionDays)
  Get-ChildItem -LiteralPath $Directory -Filter 't3code-*.log' -File -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -lt $cutoff } |
    Remove-Item -Force -ErrorAction SilentlyContinue
}

# Return the parent Process if this script was launched directly under conhost.exe.
function Get-ConhostParent {
  try {
    $self = Get-CimInstance Win32_Process -Filter "ProcessId = $PID" -ErrorAction Stop
    if ($null -eq $self -or -not $self.ParentProcessId) {
      return $null
    }
    $parent = [System.Diagnostics.Process]::GetProcessById([int]$self.ParentProcessId)
    if ($parent.ProcessName -ieq 'conhost') {
      return $parent
    }
    $parent.Dispose()
  } catch {}
  return $null
}

# Terminate RootPid and all descendant processes bottom-up without spawning external tools.
function Stop-ProcessTree([int]$RootPid) {
  $all = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Select-Object ProcessId, ParentProcessId)
  $ordered = [System.Collections.Generic.List[int]]::new()
  $queue = [System.Collections.Generic.Queue[int]]::new()
  $queue.Enqueue($RootPid)

  while ($queue.Count -gt 0) {
    $current = $queue.Dequeue()
    $ordered.Add($current)
    foreach ($proc in $all) {
      if ([int]$proc.ParentProcessId -eq $current) {
        $queue.Enqueue([int]$proc.ProcessId)
      }
    }
  }

  for ($i = $ordered.Count - 1; $i -ge 0; $i--) {
    try {
      Stop-Process -Id $ordered[$i] -Force -ErrorAction SilentlyContinue
    } catch {}
  }
}

$utf8 = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = $utf8

$stateDir = Join-Path $env:LOCALAPPDATA 'mise-t3code'
$logDir = Join-Path $stateDir 'logs'
$logRetentionDays = 14
$logFile = $null

New-Item -ItemType Directory -Force -Path $logDir | Out-Null

$mutex = [System.Threading.Mutex]::new($false, 'Local\mise-t3code-server-mutex')
$hasMutex = $false
$conhostParent = $null
$child = $null

try {
  try {
    $hasMutex = $mutex.WaitOne(0)
  } catch [System.Threading.AbandonedMutexException] {
    $hasMutex = $true
  }

  if (-not $hasMutex) {
    exit 0
  }

  Remove-StaleLogs -Directory $logDir -RetentionDays $logRetentionDays

  $miseBin = (Get-Command mise.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
  $startedAt = Get-Date
  $logFile = Join-Path $logDir "t3code-$($startedAt.ToString('yyyy-MM-dd_HH-mm-ss')).log"

  $header = @(
    'Mise T3 Code Server Log'
    '======================='
    "Started: $($startedAt.ToString('o'))"
    "Mise:    $miseBin"
    "Port:    $Port"
    "Machine: $env:COMPUTERNAME"
    "User:    $env:USERNAME"
    ''
  ) -join "`r`n"
  [System.IO.File]::WriteAllText($logFile, "$header`r`n", $utf8)

  $conhostParent = Get-ConhostParent

  # Discard stdout so startup pairing tokens and QR codes are never written to disk;
  # append stderr to the log file for crash diagnostics (matching Linux systemd config).
  $cmdSpec = "`"`"$miseBin`" exec -- t3 serve --lan --port $Port 1>nul 2>>`"$logFile`"`""
  $psi = [System.Diagnostics.ProcessStartInfo]::new(
    (Join-Path $env:SystemRoot 'System32\cmd.exe'),
    "/d /c $cmdSpec"
  )
  $psi.WorkingDirectory = $HOME
  $psi.UseShellExecute = $false

  $child = [System.Diagnostics.Process]::Start($psi)

  while (-not $child.HasExited -and ($null -eq $conhostParent -or -not $conhostParent.HasExited)) {
    Start-Sleep -Milliseconds 200
  }

  if ($null -ne $conhostParent -and $conhostParent.HasExited -and -not $child.HasExited) {
    Stop-ProcessTree -RootPid $child.Id
    [void]$child.WaitForExit(5000)
    $stoppedAt = Get-Date
    $footer = "`r`n=======================`r`nStopped:   $($stoppedAt.ToString('o')) (Task Scheduler ended parent conhost)`r`n"
    [System.IO.File]::AppendAllText($logFile, $footer, $utf8)
    exit 0
  }

  $exitCode = $child.ExitCode
  $finishedAt = Get-Date
  $footer = "`r`n=======================`r`nFinished:  $($finishedAt.ToString('o'))`r`nExit code: $exitCode`r`n"
  [System.IO.File]::AppendAllText($logFile, $footer, $utf8)
  exit $exitCode
} catch {
  $errMsg = $_.Exception.Message
  if ($logFile -and (Test-Path -LiteralPath $logFile)) {
    [System.IO.File]::AppendAllText($logFile, "`r`nERROR: $errMsg`r`n", $utf8)
  }
  exit 1
} finally {
  if ($null -ne $child) {
    if (-not $child.HasExited) {
      Stop-ProcessTree -RootPid $child.Id
      [void]$child.WaitForExit(5000)
    }
    $child.Dispose()
  }
  if ($null -ne $conhostParent) {
    $conhostParent.Dispose()
  }
  if ($hasMutex) {
    [void]$mutex.ReleaseMutex()
  }
  $mutex.Dispose()
}
