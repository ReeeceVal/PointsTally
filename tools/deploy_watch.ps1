<#
Copies the built field (bin\PointTally.prg) onto the Vivoactive 5 over USB (MTP), into
GARMIN\Apps. The watch installs it when it's unplugged, and the .prg then disappears from Apps.

Usually run through Deploy-Watch.cmd in the repo root:
    Deploy-Watch.cmd            build, then copy
    Deploy-Watch.cmd -NoBuild   copy what's already in bin\

MTP won't overwrite, so a PointTally.prg already in GARMIN\Apps (copied but not installed yet)
is first moved off the watch into watch_data\replaced\. The copy is then read back and its hash
compared with the local file, since MTP reports no sizes. Exit codes: 0 copied, 2 watch not
found, 1 other error.
#>
param(
    [switch]$NoBuild
)
$ErrorActionPreference = 'Stop'

$Root = Split-Path $PSScriptRoot -Parent
$Prg = Join-Path $Root 'bin\PointTally.prg'
$Work = Join-Path $Root 'watch_data'
$Staging = Join-Path $Work '.deploy_staging'
$MtpFlags = 4 + 16 + 1024  # no progress UI, yes to all, no error UI

$shell = New-Object -ComObject Shell.Application

function Get-SubFolder($folder, [string]$name) {
    $item = $folder.Items() | Where-Object { $_.IsFolder -and $_.Name -eq $name } | Select-Object -First 1
    if (-not $item) { throw "Folder '$name' not found on the watch." }
    return $item.GetFolder
}

# Explorer may hide the extension in MTP item names, so match with or without it.
function Find-Prg($folder) {
    return $folder.Items() | Where-Object { -not $_.IsFolder -and ($_.Name -ieq 'PointTally.prg' -or $_.Name -ieq 'PointTally') } |
        Select-Object -First 1
}

function Wait-Until([scriptblock]$condition, [int]$seconds) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) {
        if (& $condition) { return $true }
        Start-Sleep -Milliseconds 250
    }
    return $false
}

function Test-Unlocked([string]$path) {
    try { [IO.File]::Open($path, 'Open', 'Read', 'None').Close(); return $true } catch { return $false }
}

function Reset-Staging {
    New-Item -ItemType Directory -Force -Path $Staging | Out-Null
    Get-ChildItem -LiteralPath $Staging -Force | Remove-Item -Force -Recurse
}

# Waits for the one file arriving in the staging folder to finish (MTP copies are
# asynchronous), then returns its path, or $null on timeout.
function Wait-Staged([int]$seconds) {
    $deadline = (Get-Date).AddSeconds($seconds)
    $lastSize = -1; $stable = 0
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 250
        $file = Get-ChildItem -LiteralPath $Staging -File | Select-Object -First 1
        if (-not $file) { continue }
        if ($file.Length -eq $lastSize -and $file.Length -gt 0 -and (Test-Unlocked $file.FullName)) { $stable++ } else { $stable = 0 }
        $lastSize = $file.Length
        if ($stable -ge 3) { return $file.FullName }
    }
    return $null
}

$device = $shell.NameSpace(17).Items() | Where-Object { $_.Name -like '*voactive*' } | Select-Object -First 1
if (-not $device) {
    Write-Host 'Watch not found. Plug the Vivoactive 5 in with its USB cable, wait for it to show'
    Write-Host 'in File Explorer (This PC), then try again.'
    exit 2
}

try {
    if (-not $NoBuild) {
        & (Join-Path $PSScriptRoot 'sim.ps1') build
        if ($LASTEXITCODE -ne 0) { throw 'Build failed, so nothing was copied.' }
    }
    if (-not (Test-Path -LiteralPath $Prg)) {
        throw "There's no bin\PointTally.prg. Run without -NoBuild to build it."
    }

    $storage = ($device.GetFolder.Items() | Select-Object -First 1).GetFolder
    $garmin = Get-SubFolder $storage 'GARMIN'
    $apps = Get-SubFolder $garmin 'Apps'

    $old = Find-Prg $apps
    if ($old) {
        Write-Host 'A PointTally.prg is already in GARMIN\Apps (copied but not installed yet).'
        Write-Host 'Moving it off the watch into watch_data\replaced\ ...'
        Reset-Staging
        $shell.NameSpace($Staging).MoveHere($old, $MtpFlags)
        $moved = Wait-Staged 120
        if (-not $moved -or -not (Wait-Until { -not (Find-Prg $apps) } 60)) {
            throw "Couldn't move the old PointTally.prg off the watch. Delete it from GARMIN\Apps by hand and try again."
        }
        $replaced = Join-Path $Work 'replaced'
        New-Item -ItemType Directory -Force -Path $replaced | Out-Null
        $backup = Join-Path $replaced ('PointTally-{0:yyyyMMdd-HHmmss}.prg' -f (Get-Date))
        Move-Item -LiteralPath $moved -Destination $backup
        Write-Host "  saved as $backup"
    }

    $built = (Get-Item -LiteralPath $Prg).LastWriteTime
    Write-Host ("Copying bin\PointTally.prg (built {0:yyyy-MM-dd HH:mm}) to GARMIN\Apps ..." -f $built)
    $apps.CopyHere($Prg, $MtpFlags)
    if (-not (Wait-Until { Find-Prg $apps } 120)) {
        throw 'The copy never showed up in GARMIN\Apps on the watch.'
    }

    Write-Host 'Checking the copy on the watch ...'
    $want = (Get-FileHash -LiteralPath $Prg).Hash
    $ok = $false
    for ($try = 1; $try -le 3 -and -not $ok; $try++) {
        Reset-Staging
        $shell.NameSpace($Staging).CopyHere((Find-Prg $apps), $MtpFlags)
        $back = Wait-Staged 120
        if ($back -and (Get-FileHash -LiteralPath $back).Hash -eq $want) { $ok = $true } else { Start-Sleep -Seconds 2 }
    }
    Remove-Item -LiteralPath $Staging -Recurse -Force
    if (-not $ok) {
        throw "The copy on the watch doesn't match bin\PointTally.prg. Delete GARMIN\Apps\PointTally.prg on the watch and try again."
    }

    $logs = (Get-SubFolder $apps 'LOGS').Items() | Where-Object { $_.Name -like 'POINTTALLY*' }
    if (-not $logs) {
        Write-Host '  ! No POINTTALLY.TXT in GARMIN\Apps\LOGS, so PointTally won''t log. Create an empty one there.'
    }

    Write-Host 'Done: PointTally.prg is on the watch and matches bin\. Unplug the watch to install it.'
    exit 0
} catch {
    Write-Host "Deploy failed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
