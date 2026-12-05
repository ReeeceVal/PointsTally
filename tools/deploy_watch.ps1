<#
Copies a built app onto a vivoactive over USB (MTP), into GARMIN\Apps. The watch installs it
when it's unplugged, and the .prg then disappears from Apps.

Usually run through Deploy-Watch.cmd in the repo root:
    Deploy-Watch.cmd                     build the field, then copy
    Deploy-Watch.cmd -NoBuild            copy what's already in apps\field\bin\
    Deploy-Watch.cmd -Project glance     the glance app (apps\glance) instead
    Deploy-Watch.cmd -Project widget     PointTally Widget (apps\widget), for a vivoactive 4
    Deploy-Watch.cmd -Project widget -Device vivoactive4s    the same, for a vivoactive 4S
    Deploy-Watch.cmd -Project api        PointTally API (apps\api), beside the glance app

MTP won't overwrite, so a .prg of the same name already in GARMIN\Apps (copied but not installed
yet) is first moved off the watch into watch_data\replaced\. The copy is then read back and its
hash compared with the local file, since MTP reports no sizes. Exit codes: 0 copied, 2 watch not
found, 1 other error. The MTP steps are in tools\kit\Watch.psm1, shared with the friends' kit
installer (ROADMAP #042).
#>
param(
    [switch]$NoBuild,
    # Which app to deploy: the data field (default), the glance app or the widget. 'spike' is the old name for glance.
    [ValidateSet('field', 'glance', 'widget', 'api', 'spike')]
    [string]$Project = 'field',
    # The watch model to build for, as Sim.cmd takes it: a product ID from the app's manifest.
    # The default is the Vivoactive 5, or the vivoactive 4 for the widget (-Device vivoactive4s
    # for the small one).
    [string]$Device = ''
)
$ErrorActionPreference = 'Stop'

$Root = Split-Path $PSScriptRoot -Parent
if ($Project -eq 'spike') {
    Write-Host '-Project spike is now -Project glance; the old name will go.' -ForegroundColor Yellow
    $Project = 'glance'
}
$IsGlance = $Project -eq 'glance'
$PrgName = switch ($Project) { 'glance' { 'Tally.prg' } 'widget' { 'TallyWidget.prg' } 'api' { 'TallyApi.prg' } default { 'PointTally.prg' } }
$PrgBase = [IO.Path]::GetFileNameWithoutExtension($PrgName)
# The on-watch log file the app writes to, which must already exist for logging to work.
$LogName = $PrgBase.ToUpper() + '.TXT'
$DefaultDevice = if ($Project -eq 'widget') { 'vivoactive4' } else { 'vivoactive5' }
if (-not $Device) {
    $Device = $DefaultDevice
}
# Sim.cmd builds other models than the default into bin\<device>\.
$DeviceDir = if ($Device -eq $DefaultDevice) { '' } else { "$Device\" }
$Prg = Join-Path $Root "apps\$Project\bin\$DeviceDir$PrgName"
$Work = Join-Path $Root 'watch_data'
$Staging = Join-Path $Work '.deploy_staging'

Import-Module (Join-Path $PSScriptRoot 'kit\Watch.psm1') -Force
$shell = New-Object -ComObject Shell.Application

# Not $device: PowerShell names ignore case, so that would overwrite the -Device parameter.
$watch = $shell.NameSpace(17).Items() | Where-Object { $_.Name -like '*voactive*' } | Select-Object -First 1
if (-not $watch) {
    Write-Host 'Watch not found. Plug the watch in with its USB cable, wait for it to show'
    Write-Host 'in File Explorer (This PC), then try again.'
    exit 2
}

try {
    if (-not $NoBuild) {
        & (Join-Path $PSScriptRoot 'sim.ps1') build -Project $Project -Device $Device
        if ($LASTEXITCODE -ne 0) { throw 'Build failed, so nothing was copied.' }
    }
    if (-not (Test-Path -LiteralPath $Prg)) {
        throw "There's no $Prg. Run without -NoBuild to build it."
    }

    $storage = ($watch.GetFolder.Items() | Select-Object -First 1).GetFolder
    $garmin = Get-SubFolder $storage 'GARMIN'
    $apps = Get-SubFolder $garmin 'Apps'

    if (Find-WatchFile $apps $PrgName) {
        Write-Host "A $PrgName is already in GARMIN\Apps (copied but not installed yet)."
        Write-Host 'Moving it off the watch into watch_data\replaced\ ...'
        $moved = Move-OldCopy $apps $PrgName $Staging
        $replaced = Join-Path $Work 'replaced'
        New-Item -ItemType Directory -Force -Path $replaced | Out-Null
        $backup = Join-Path $replaced ("$PrgBase-{0:yyyyMMdd-HHmmss}.prg" -f (Get-Date))
        Move-Item -LiteralPath $moved -Destination $backup
        Write-Host "  saved as $backup"
    }

    $built = (Get-Item -LiteralPath $Prg).LastWriteTime
    Write-Host ("Copying $PrgName (built {0:yyyy-MM-dd HH:mm}) to GARMIN\Apps ..." -f $built)
    Write-Host 'Checking the copy on the watch ...'
    Copy-ToWatch $apps $Prg $Staging

    # Logging only works into a file that already exists, so create an empty one if it's missing.
    # The glance app was ReconSpike.prg before ROADMAP #016, and a watch keeps the file name an app
    # was first installed under, so there it logs to RECONSPIKE.TXT and a TALLY.TXT stays empty
    # (found 11 Oct, ROADMAP #032).
    $logNames = @("$PrgBase*")
    if ($IsGlance) { $logNames += 'ReconSpike*' }
    switch (New-WatchLog $apps $LogName $logNames $Staging) {
        'created' { Write-Host "  Created an empty $LogName in GARMIN\Apps\LOGS, so $PrgBase can log." }
        'failed' { Write-Host "  ! Couldn't create $LogName in GARMIN\Apps\LOGS. Create an empty one there by hand." }
    }

    Write-Host "Done: $PrgName is on the watch and matches the build. Unplug the watch to install it."
    exit 0
} catch {
    Write-Host "Deploy failed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
