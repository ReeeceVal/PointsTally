<#
The friends' kit installer's logic, apart from its window (ROADMAP #042), so the tests can run
it: the problem screens' words, the kit's models and how a watch is matched to one, the
"was it unzipped?" check, and the report saved to the Desktop.

The words follow docs\SHARING.md "Friendly failures": a plain headline, one to three physical
things to try, and never a technical word ("MTP", "device", "exception", "path").
#>
# The analyzer doesn't count Export-ModuleMember -Variable as a use.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'StillStuck', Justification = 'Exported for install.ps1.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'ReportName', Justification = 'Exported for install.ps1.')]
param()

# Problems 9 (Windows won't run the installer) and 11 (a locked PC) are shown by
# Install-Tally.cmd, since this never gets to run then; their words are here so the tests check
# them with the rest.
$Problems = @{
    1  = @{ Headline = "The files weren't unzipped first"
            Steps = @('Right-click the zip file and choose Extract All.',
                      'Open the new folder, and double-click Install-Tally there.') }
    2  = @{ Headline = "I can't see your watch"
            Steps = @('Wake the watch by pressing a button.',
                      'Plug it straight into this PC with the cable that came with the watch, not through a hub or a screen. Some cables only charge.',
                      'Close Garmin Express if it is open.') }
    3  = @{ Headline = 'I can see more than one Garmin'
            Steps = @('Unplug everything except the watch, then click Try again.') }
    4  = @{ Headline = "Your watch isn't supported yet"
            Steps = @('Nothing was copied to your watch.',
                      'Send me the name above, so I can add your watch.') }
    5  = @{ Headline = "Your watch is plugged in, but I can't open it"
            Steps = @('Unplug the watch, wait 10 seconds, and plug it back in.',
                      'Close Garmin Express if it is open.',
                      'Restart the watch, then click Try again.') }
    6  = @{ Headline = 'An older copy is stuck on the watch'
            Steps = @('Unplug the watch and wait a minute: it installs the older copy.',
                      'Plug it back in and click Try again.') }
    7  = @{ Headline = "The copy didn't finish"
            Steps = @('Keep the watch plugged in until this window says Done, and click Try again.',
                      'If it happens again, the watch may be full: delete some music, then try again.') }
    8  = @{ Headline = 'The copy came out damaged'
            Steps = @('Click Try again.',
                      'If it happens again, try another cable or another USB port.') }
    9  = @{ Headline = "Windows won't let this run on this PC"
            Steps = @('Try a home PC: work laptops often block this.',
                      'Or copy the app by hand: see "Without the installer" in How to install.') }
    10 = @{ Headline = 'Something unexpected happened'
            Steps = @('Click Try again once.',
                      'If it happens again, send me a photo of this window.') }
    11 = @{ Headline = 'This PC is locked by whoever looks after it'
            Steps = @('Copy the app by hand: in How to install, which I''ve opened, follow "Without the installer". I''ve opened the folder with the app too.',
                      'Or try a home PC, if you have one.',
                      'To see if this is a school or work PC: Settings, Accounts, Access work or school.') }
}

$StillStuck = 'Still stuck? Send me a photo of this window, and the file "Tally install report.txt" from your Desktop.'
$ReportName = 'Tally install report.txt'

function Get-Problem([int]$Number) {
    if ($Problems.ContainsKey($Number)) { return $Problems[$Number] }
    return $Problems[10]
}

function Read-KitModelList([string]$Path) {
    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json).models
}

# Which of the repo's apps a kit model gets: the glance app (Tally.prg), or PointTally Widget
# (TallyWidget.prg, ROADMAP #052) on a watch without glances. Name is what the installer calls it
# to a friend, as the watch lists it. The log is named after the .prg; a watch that first had the
# glance app as the #027 spike logs to ReconSpike.TXT. DefaultDevice is the watch tools\sim.ps1
# builds into the app's bin\ (any other goes to bin\<device>\); keep the two in step.
function Get-KitApp($Model) {
    if ($Model.app -eq 'widget') {
        return @{ Project = 'widget'; Name = 'PointTally Widget'; Prg = 'TallyWidget.prg'; Log = 'TALLYWIDGET.TXT'
            LogPatterns = @('TALLYWIDGET*'); DefaultDevice = 'vivoactive4' }
    }
    return @{ Project = 'glance'; Name = 'Tally'; Prg = 'Tally.prg'; Log = 'TALLY.TXT'
        LogPatterns = @('TALLY*', 'ReconSpike*'); DefaultDevice = 'vivoactive5' }
}

# The kit model for a watch: by part number first, then by its exact name (GarminDevice.xml's
# description or the name Windows shows), so the fenix 7X Pro never passes for the fenix 7X.
# Returns $null for a watch the kit doesn't have.
function Find-KitModel($Models, [string]$PartNumber, [string[]]$Names) {
    if ($PartNumber) {
        foreach ($m in $Models) {
            if ($m.partNumbers -contains $PartNumber.ToUpperInvariant()) { return $m }
        }
        # A part number the kit doesn't know is a model it doesn't have, whatever its name says.
        return $null
    }
    foreach ($name in $Names) {
        if (-not $name) { continue }
        foreach ($m in $Models) {
            foreach ($known in $m.mtpNames) {
                if ($name.Trim() -ieq $known) { return $m }
            }
        }
    }
    return $null
}

# Whether the kit runs from an unzipped folder: Explorer runs a file opened inside a zip from a
# temporary folder, without the rest of the kit beside it.
function Test-KitUnzipped([string]$KitRoot) {
    if ($KitRoot -match '\\Temp\d*_[^\\]*\.zip(\\|$)') { return $false }
    return (Test-Path -LiteralPath (Join-Path $KitRoot 'watches') -PathType Container) -and
        (Test-Path -LiteralPath (Join-Path $KitRoot 'kit\models.json') -PathType Leaf)
}

# The report's text. The user name is replaced with %USERNAME% everywhere, so a path in an
# error message doesn't carry it.
function Format-InstallReport([hashtable]$Facts, [string]$UserName = $env:USERNAME) {
    $lines = @('Tally install report', '')
    foreach ($key in 'Time', 'Problem', 'Step', 'Kit version', 'Windows', 'What Windows can see', 'Watch model read', 'Error') {
        $value = $Facts[$key]
        if ($value -is [array]) { $value = ($value -join '; ') }
        if ($null -eq $value -or "$value" -eq '') { $value = '(none)' }
        $lines += "${key}: $value"
    }
    $text = ($lines -join "`r`n") + "`r`n"
    if ($UserName) {
        $text = [regex]::Replace($text, [regex]::Escape($UserName), '%USERNAME%', 'IgnoreCase')
    }
    return $text
}

# The kit's version (#046): the apps' version for a release, which HEAD must carry as its
# v<version> tag; a draft adds the commit and DRAFT. $null when it isn't a release and not a draft.
function Get-KitVersion([string]$Version, [string]$Commit, [string[]]$Tags, [switch]$Draft) {
    if ($Draft) { return "$Version-$Commit-DRAFT" }
    if (@($Tags) -contains "v$Version") { return $Version }
    return $null
}

# Whether a watch's settings file (GARMIN\Apps\SETTINGS\<name>.SET) is a store install of the
# glance app (store-log-name): it holds the glance app's own keys, which the field's and other
# apps' don't, under a name none of the repo's sideloaded apps use. Name is the file's name
# without its extension. TallyApi, the API test build, shares the glance app's keys, and was taken
# for a store install until dev-channel found its log saved as TALLYSTORE_TallyApi.TXT.
function Test-StoreTallySetting([string]$Name, [byte[]]$Bytes) {
    if (@('PointTally', 'ReconSpike', 'Tally', 'TallyWidget', 'TallyApi') -contains $Name) { return $false }
    $text = [Text.Encoding]::GetEncoding(28591).GetString($Bytes)
    return $text.Contains('weeklyGoal') -and $text.Contains('stepAlerts')
}

Export-ModuleMember -Function Get-Problem, Read-KitModelList, Get-KitApp, Find-KitModel, Test-KitUnzipped, Format-InstallReport, Get-KitVersion, Test-StoreTallySetting `
    -Variable Problems, StillStuck, ReportName
