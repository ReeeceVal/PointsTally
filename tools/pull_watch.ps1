<#
Copies PointTally's log files and recent activity FIT files off the Vivoactive 5 over USB (MTP).
Nothing on the watch is changed or deleted. The one write: a store install of the glance app
(found by its settings, as it has a generated name) gets a one-newline log file if it has none, since
the watch only logs to a file that exists (store-log-name).

A vivoactive 4 or 4S running PointTally Widget (ROADMAP #052, a friend's watch) goes into
watch_data\widget\ instead, so its activities and its quality ledger stay apart from the VA5's.
The watch is told apart by its part number in GARMIN\GarminDevice.xml, as the friends' kit
installer does (tools\kit\models.json), and only by its name and logs when that can't be read.

Usually run through Check-Watch.cmd in the repo root. By hand:
    powershell -ExecutionPolicy Bypass -File tools\pull_watch.ps1 [-Days 28] [-AllFit]

Output goes to watch_data\ (gitignored): logs\ is replaced on every run, and fit\ only gains the
activities it doesn't have yet. The glance app's logs are saved under names that say which build
wrote them (dev-channel, docs\CHANNELS.md): the dev build's as TALLYDEV_<its name on the watch>
(ReconSpike.TXT is TALLYDEV_ReconSpike.TXT), a store install's as TALLYSTORE_<name>. Then
logs\BUILDS.txt lists every log with the build that wrote it. Exit codes: 0 copied, 1 other error, 2 no watch (or more than
one) to copy from, 3 copied from a widget watch (into watch_data\widget\), 4 an error on a
widget watch.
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
Import-Module (Join-Path $PSScriptRoot 'kit\Kit.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'kit\Watch.psm1') -Force

function Test-Unlocked([string]$path) {
    try { [IO.File]::Open($path, 'Open', 'Read', 'None').Close(); return $true } catch { return $false }
}

# MTP copies are asynchronous and won't overwrite, so each file goes into an empty staging
# folder, is waited on until its size settles, then moved to its real place.
function Copy-FromWatch($item, [string]$destDir, [string]$staging, [string]$prefix = '') {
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
            Move-Item -LiteralPath $file.FullName -Destination (Join-Path $destDir ($prefix + $file.Name)) -Force
            return $true
        }
    }
    Write-Host "  ! timed out copying $($item.Name)"
    return $false
}

# Each Garmin watch plugged in, with its kit model, or $null when neither its part number nor its
# name is in models.json. The ones this copies from: the Vivoactive 5 and the widget's watches,
# and, when the model can't be told, any vivoactive (as before #052).
$models = @(Read-KitModelList (Join-Path $PSScriptRoot 'kit\models.json'))
$watches = @(Find-GarminDeviceList | ForEach-Object {
    $read = Read-WatchModel $_.Garmin (Join-Path $env:TEMP 'PointTally-pull-model')
    $model = if ($read) { Find-KitModel $models $read.PartNumber @($read.Description, $_.Name) } else { Find-KitModel $models '' @($_.Name) }
    @{ Name = $_.Name; Garmin = $_.Garmin; Model = $model }
})
$pullable = @($watches | Where-Object {
    if ($_.Model) { $_.Model.id -eq 'vivoactive5' -or (Get-KitApp $_.Model).Project -eq 'widget' } else { $_.Name -like '*voactive*' }
})
if ($pullable.Count -ne 1) {
    if ($pullable.Count -gt 1) {
        Write-Host "More than one watch is plugged in ($(($pullable | ForEach-Object { $_.Name }) -join ', '))."
        Write-Host "Unplug all but the one to copy from, then try again."
    } else {
        Write-Host "Watch not found. Plug the Vivoactive 5 (or a vivoactive 4 with PointTally Widget) in with"
        Write-Host "its USB cable, wait for it to show in File Explorer (This PC), then try again."
    }
    exit 2
}
$watch = $pullable[0]
# Known before anything below can fail, so a failure still says which watch it was. A watch whose
# model can't be told is decided by its name and logs, once they are read.
$isWidget = [bool]($watch.Model -and (Get-KitApp $watch.Model).Project -eq 'widget')

try {
    $garmin = $watch.Garmin
    # A watch the installer couldn't make GARMIN\Apps\LOGS on has no logs, but its activities
    # are still worth copying.
    $logsFolder = (Get-SubFolder $garmin 'Apps').Items() | Where-Object { $_.IsFolder -and $_.Name -eq 'LOGS' } |
        Select-Object -First 1
    $logItems = if ($logsFolder) { @($logsFolder.GetFolder.Items() | Where-Object { -not $_.IsFolder }) } else { @() }
    if (-not $watch.Model) {
        $isWidget = [bool]($watch.Name -like '*voactive 4*' -or ($logItems | Where-Object { $_.Name -like 'TALLYWIDGET*' }))
    }
    if ($isWidget -and -not $PSBoundParameters.ContainsKey('Out')) { $Out = Join-Path $Out 'widget' }
    if ($isWidget) { Write-Host "A watch with PointTally Widget: copying into $Out" }
    $logsDir = Join-Path $Out 'logs'
    $fitDir = Join-Path $Out 'fit'
    $staging = Join-Path $Out '.staging'
    foreach ($d in $Out, $logsDir, $fitDir, $staging) { New-Item -ItemType Directory -Force -Path $d | Out-Null }

    # A store install of the glance app (store-log-name) has a generated name and logs only once
    # LOGS\<name>.TXT exists, so it's found by its settings and its log made here: the one thing
    # this ever writes to the watch. Its log is saved as TALLYSTORE_<name>.TXT, which tells
    # quality_report.py it's that copy's, not the kit's.
    $storeNames = @()
    if (-not $isWidget) {
        $apps = Get-SubFolder $garmin 'Apps'
        $storeStaging = Join-Path $Out '.staging_store'
        $storeNames = @(Find-StoreTallyList $apps $storeStaging)
        foreach ($name in $storeNames) {
            Write-Host "PointTally from the store is on the watch as $name"
            if ($logItems | Where-Object { $_.Name -like "$name*" }) { continue }
            if ((New-WatchLog $apps "$name.TXT" @("$name*") $storeStaging) -eq 'failed') {
                Write-Host "  ! Couldn't create LOGS\$name.TXT on the watch, so it can't log yet"
            } else {
                Write-Host "  Created LOGS\$name.TXT on the watch: it logs from the next time it runs"
                # New-WatchLog may have made LOGS itself, so read it again.
                $logsFolder = $apps.Items() | Where-Object { $_.IsFolder -and $_.Name -eq 'LOGS' } | Select-Object -First 1
                $logItems = if ($logsFolder) { @($logsFolder.GetFolder.Items() | Where-Object { -not $_.IsFolder }) } else { @() }
            }
        }
    }

    Write-Host "Copying log files..."
    $newLogs = Join-Path $Out '.logs_new'
    if (Test-Path -LiteralPath $newLogs) { Remove-Item -LiteralPath $newLogs -Recurse -Force }
    New-Item -ItemType Directory -Path $newLogs | Out-Null
    $logsOk = [bool]$logsFolder
    if (-not $logsFolder) { Write-Host "  ! No GARMIN\Apps\LOGS folder on the watch" }
    foreach ($item in $logItems) {
        $base = [IO.Path]::GetFileNameWithoutExtension($item.Name)
        # The dev build (dev-channel): the sideloaded glance app, whose log is ReconSpike.TXT on a
        # watch that had the spike, else TALLY.TXT.
        $prefix = if ($storeNames -contains $base) { 'TALLYSTORE_' }
                  elseif (-not $isWidget -and @('ReconSpike', 'Tally') -contains $base) { 'TALLYDEV_' } else { '' }
        $whose = if ($prefix -eq 'TALLYSTORE_') { 'the store''s' } else { 'the dev build''s' }
        Write-Host "  $($item.Name)$(if ($prefix) { " ($whose, saved as $prefix$($item.Name))" })"
        if (-not (Copy-FromWatch $item $newLogs $staging $prefix)) { $logsOk = $false }
    }
    if ($logsOk) {
        # Swap the files rather than the folder, which fails if a window has it open.
        Get-ChildItem -LiteralPath $logsDir -File | Remove-Item -Force
        Get-ChildItem -LiteralPath $newLogs -File | Move-Item -Destination $logsDir -Force
        Remove-Item -LiteralPath $newLogs -Recurse -Force
        # Which build wrote each log (dev-channel), for whoever reads them next.
        & py (Join-Path $PSScriptRoot 'quality_report.py') --builds $logsDir | Out-Null
        if ($LASTEXITCODE -eq 0) { Write-Host "  Which build wrote each: $(Join-Path $logsDir 'BUILDS.txt')" }
        else { Write-Host "  ! couldn't write BUILDS.txt (which build wrote each log)" }
    } else {
        Write-Host "  ! kept the previous copy of the logs because they couldn't all be copied"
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
    if ($isWidget) { exit 4 }
    exit 1
}
