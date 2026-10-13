<#
Copies a built app onto the Vivoactive 5 over USB (MTP), into GARMIN\Apps. The watch installs it
when it's unplugged, and the .prg then disappears from Apps.

Usually run through Deploy-Watch.cmd in the repo root:
    Deploy-Watch.cmd                     build the field, then copy
    Deploy-Watch.cmd -NoBuild            copy what's already in apps\field\bin\
    Deploy-Watch.cmd -Project glance     the glance app (apps\glance) instead

MTP won't overwrite, so a .prg of the same name already in GARMIN\Apps (copied but not installed
yet) is first moved off the watch into watch_data\replaced\. The copy is then read back and its
hash compared with the local file, since MTP reports no sizes. Exit codes: 0 copied, 2 watch not
found, 1 other error.
#>
param(
    [switch]$NoBuild,
    # Which app to deploy: the data field (default) or the glance app. 'spike' is the old name for glance.
    [ValidateSet('field', 'glance', 'spike')]
    [string]$Project = 'field'
)
$ErrorActionPreference = 'Stop'

$Root = Split-Path $PSScriptRoot -Parent
if ($Project -eq 'spike') {
    Write-Host '-Project spike is now -Project glance; the old name will go.' -ForegroundColor Yellow
    $Project = 'glance'
}
$IsGlance = $Project -eq 'glance'
$PrgName = if ($IsGlance) { 'Tally.prg' } else { 'PointTally.prg' }
$PrgBase = [IO.Path]::GetFileNameWithoutExtension($PrgName)
# The on-watch log file the app writes to, which must already exist for logging to work.
$LogName = if ($IsGlance) { 'TALLY.TXT' } else { 'POINTTALLY.TXT' }
$Prg = Join-Path $Root "apps\$Project\bin\$PrgName"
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
    return $folder.Items() | Where-Object { -not $_.IsFolder -and ($_.Name -ieq $PrgName -or $_.Name -ieq $PrgBase) } |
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
        & (Join-Path $PSScriptRoot 'sim.ps1') build -Project $Project
        if ($LASTEXITCODE -ne 0) { throw 'Build failed, so nothing was copied.' }
    }
    if (-not (Test-Path -LiteralPath $Prg)) {
        throw "There's no $Prg. Run without -NoBuild to build it."
    }

    $storage = ($device.GetFolder.Items() | Select-Object -First 1).GetFolder
    $garmin = Get-SubFolder $storage 'GARMIN'
    $apps = Get-SubFolder $garmin 'Apps'

    $old = Find-Prg $apps
    if ($old) {
        Write-Host "A $PrgName is already in GARMIN\Apps (copied but not installed yet)."
        Write-Host 'Moving it off the watch into watch_data\replaced\ ...'
        Reset-Staging
        $shell.NameSpace($Staging).MoveHere($old, $MtpFlags)
        $moved = Wait-Staged 120
        if (-not $moved -or -not (Wait-Until { -not (Find-Prg $apps) } 60)) {
            throw "Couldn't move the old $PrgName off the watch. Delete it from GARMIN\Apps by hand and try again."
        }
        $replaced = Join-Path $Work 'replaced'
        New-Item -ItemType Directory -Force -Path $replaced | Out-Null
        $backup = Join-Path $replaced ("$PrgBase-{0:yyyyMMdd-HHmmss}.prg" -f (Get-Date))
        Move-Item -LiteralPath $moved -Destination $backup
        Write-Host "  saved as $backup"
    }

    $built = (Get-Item -LiteralPath $Prg).LastWriteTime
    Write-Host ("Copying $PrgName (built {0:yyyy-MM-dd HH:mm}) to GARMIN\Apps ..." -f $built)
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
        throw "The copy on the watch doesn't match $Prg. Delete GARMIN\Apps\$PrgName on the watch and try again."
    }

    # Logging only works into a file that already exists, so create an empty one if it's missing.
    # The glance app was ReconSpike.prg before ROADMAP #016, and a watch keeps the file name an app
    # was first installed under, so there it logs to RECONSPIKE.TXT and a TALLY.TXT stays empty
    # (found 11 Oct, ROADMAP #032).
    $logFolder = Get-SubFolder $apps 'LOGS'
    $logNames = @("$PrgBase*")
    if ($IsGlance) { $logNames += 'ReconSpike*' }
    $logs = $logFolder.Items() | Where-Object { $name = $_.Name; $logNames | Where-Object { $name -like $_ } }
    if (-not $logs) {
        Reset-Staging
        $empty = Join-Path $Staging $LogName
        [IO.File]::WriteAllBytes($empty, [byte[]]@())
        $logFolder.CopyHere($empty, $MtpFlags)
        if (Wait-Until { $logFolder.Items() | Where-Object { $_.Name -like "$PrgBase*" } } 30) {
            Write-Host "  Created an empty $LogName in GARMIN\Apps\LOGS, so $PrgBase can log."
        } else {
            Write-Host "  ! Couldn't create $LogName in GARMIN\Apps\LOGS. Create an empty one there by hand."
        }
        Remove-Item -LiteralPath $Staging -Recurse -Force
    }

    Write-Host "Done: $PrgName is on the watch and matches the build. Unplug the watch to install it."
    exit 0
} catch {
    Write-Host "Deploy failed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
