<#
Copies PointTally's log files and recent activity FIT files off the Vivoactive 5 over USB (MTP).
Read-only on the watch: nothing there is changed or deleted.

A vivoactive 4 or 4S running PointTally Widget (ROADMAP #052, a friend's watch) goes into
watch_data\widget\ instead, so its activities and its quality ledger stay apart from the VA5's.

Usually run through Check-Watch.cmd in the repo root. By hand:
    powershell -ExecutionPolicy Bypass -File tools\pull_watch.ps1 [-Days 28] [-AllFit]

Output goes to watch_data\ (gitignored): logs\ is replaced on every run, and fit\ only gains the
activities it doesn't have yet. Exit codes: 0 copied, 3 copied from a widget watch (into
watch_data\widget\), 2 watch not found, 1 other error.
#>
param(
    # Only copy activities from the last N days (by the date in the file name).
    [int]$Days = 28,
    # Copy every activity on the watch, however old.
    [switch]$AllFit,
    [string]$Out = (Join-Path (Split-Path $PSScriptRoot -Parent) 'watch_data')
)
$ErrorActionPreference = 'Stop'

$shell = New-Object -ComObject Shell.Application

function Get-SubFolder($folder, [string]$name) {
    $item = $folder.Items() | Where-Object { $_.IsFolder -and $_.Name -eq $name } | Select-Object -First 1
    if (-not $item) { throw "Folder '$name' not found on the watch." }
    return $item.GetFolder
}

function Test-Unlocked([string]$path) {
    try { [IO.File]::Open($path, 'Open', 'Read', 'None').Close(); return $true } catch { return $false }
}

# MTP copies are asynchronous and won't overwrite, so each file goes into an empty staging
# folder, is waited on until its size settles, then moved to its real place.
function Copy-FromWatch($item, [string]$destDir, [string]$staging) {
    Get-ChildItem -LiteralPath $staging -Force | Remove-Item -Force -Recurse
    $shell.NameSpace($staging).CopyHere($item, 4 + 16 + 1024)
    $deadline = (Get-Date).AddSeconds(120)
    $lastSize = -1; $stable = 0
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 250
        $file = Get-ChildItem -LiteralPath $staging -File | Select-Object -First 1
        if (-not $file) { continue }
        if ($file.Length -eq $lastSize -and (Test-Unlocked $file.FullName)) { $stable++ } else { $stable = 0 }
        $lastSize = $file.Length
        # An empty file (a fresh log) looks the same as one that hasn't arrived yet, so wait longer.
        if ($stable -ge 3 -and ($file.Length -gt 0 -or $stable -ge 10)) {
            Move-Item -LiteralPath $file.FullName -Destination (Join-Path $destDir $file.Name) -Force
            return $true
        }
    }
    Write-Host "  ! timed out copying $($item.Name)"
    return $false
}

$device = $shell.NameSpace(17).Items() | Where-Object { $_.Name -like '*voactive*' } | Select-Object -First 1
if (-not $device) {
    Write-Host "Watch not found. Plug the Vivoactive 5 in with its USB cable, wait for it to show"
    Write-Host "in File Explorer (This PC), then try again."
    exit 2
}

try {
    $storage = ($device.GetFolder.Items() | Select-Object -First 1).GetFolder
    $garmin = Get-SubFolder $storage 'GARMIN'
    $logItems = @((Get-SubFolder (Get-SubFolder $garmin 'Apps') 'LOGS').Items() | Where-Object { -not $_.IsFolder })
    $isWidget = [bool]($device.Name -like '*voactive 4*' -or ($logItems | Where-Object { $_.Name -like 'TALLYWIDGET*' }))
    if ($isWidget -and -not $PSBoundParameters.ContainsKey('Out')) { $Out = Join-Path $Out 'widget' }
    if ($isWidget) { Write-Host "A watch with PointTally Widget: copying into $Out" }
    $logsDir = Join-Path $Out 'logs'
    $fitDir = Join-Path $Out 'fit'
    $staging = Join-Path $Out '.staging'
    foreach ($d in $Out, $logsDir, $fitDir, $staging) { New-Item -ItemType Directory -Force -Path $d | Out-Null }

    Write-Host "Copying log files..."
    $newLogs = Join-Path $Out '.logs_new'
    if (Test-Path -LiteralPath $newLogs) { Remove-Item -LiteralPath $newLogs -Recurse -Force }
    New-Item -ItemType Directory -Path $newLogs | Out-Null
    $logsOk = $true
    foreach ($item in $logItems) {
        Write-Host "  $($item.Name)"
        if (-not (Copy-FromWatch $item $newLogs $staging)) { $logsOk = $false }
    }
    if ($logsOk) {
        # Swap the files rather than the folder, which fails if a window has it open.
        Get-ChildItem -LiteralPath $logsDir -File | Remove-Item -Force
        Get-ChildItem -LiteralPath $newLogs -File | Move-Item -Destination $logsDir -Force
        Remove-Item -LiteralPath $newLogs -Recurse -Force
    } else {
        Write-Host "  ! kept the previous copy of the logs because a copy failed"
    }
    if ($isWidget -and -not ($logItems | Where-Object { $_.Name -like 'TALLYWIDGET*' })) {
        Write-Host "  ! No TALLYWIDGET.TXT on the watch, so PointTally Widget can't log. Create an empty"
        Write-Host "    TALLYWIDGET.TXT in GARMIN\Apps\LOGS on the watch to turn logging on."
    } elseif (-not $isWidget -and -not ($logItems | Where-Object { $_.Name -like 'POINTTALLY*' })) {
        Write-Host "  ! No POINTTALLY.TXT on the watch, so PointTally can't log. Create an empty"
        Write-Host "    POINTTALLY.TXT in GARMIN\Apps\LOGS on the watch to turn logging on."
    }

    $have = @{}
    Get-ChildItem -LiteralPath $fitDir -File | ForEach-Object { $have[$_.BaseName.ToLower()] = $true }
    $cutoff = (Get-Date).Date.AddDays(-$Days)
    $todo = @()
    foreach ($item in (Get-SubFolder $garmin 'Activity').Items()) {
        if ($item.IsFolder) { continue }
        $base = [IO.Path]::GetFileNameWithoutExtension($item.Name).ToLower()
        if ($have.ContainsKey($base) -or $have.ContainsKey($item.Name.ToLower())) { continue }
        $started = [datetime]::MinValue
        $dated = [datetime]::TryParseExact($item.Name.Substring(0, [Math]::Min(19, $item.Name.Length)),
            'yyyy-MM-dd-HH-mm-ss', $null, 'None', [ref]$started)
        if (-not $AllFit -and $dated -and $started -lt $cutoff) { continue }
        $todo += $item
    }
    $scope = if ($AllFit) { "all" } else { "last $Days days" }
    Write-Host "Copying $($todo.Count) new activities ($scope)..."
    $n = 0
    foreach ($item in $todo) {
        $n++
        Write-Host "  [$n/$($todo.Count)] $($item.Name)"
        [void](Copy-FromWatch $item $fitDir $staging)
    }
    Remove-Item -LiteralPath $staging -Recurse -Force
    Write-Host "Done. Copied into $Out"
    if ($isWidget) { exit 3 }
    exit 0
} catch {
    Write-Host "Copy failed: $($_.Exception.Message)"
    exit 1
}
