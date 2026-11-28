<#
The watch over USB (MTP), shared by tools\deploy_watch.ps1 and the friends' kit installer
(tools\kit\install.ps1, ROADMAP #042), so a fix reaches both.

MTP has no drive letter, reports no sizes or dates, and won't overwrite a file, and its copies
are asynchronous. So a copy is made into a local staging folder and waited for, a file already
on the watch is moved off first, and a copy onto the watch is read back and compared by hash.

Every failure throws an exception carrying a problem number in .Data['Problem'] (the
installer's screens, docs\SHARING.md "Friendly failures") and the step in .Data['Step'].
Deploy-Watch prints the message; the installer shows the problem's screen.
#>

$MtpFlags = 4 + 16 + 1024  # no progress UI, yes to all, no error UI
$script:Shell = New-Object -ComObject Shell.Application

# The problems the module can raise (the rest are the installer's own).
$P_CANT_OPEN = 5
$P_OLD_STUCK = 6
$P_NOT_ARRIVED = 7
$P_DAMAGED = 8

function New-KitProblem([int]$Number, [string]$Step, [string]$Message) {
    $e = New-Object System.Exception $Message
    $e.Data['Problem'] = $Number
    $e.Data['Step'] = $Step
    return $e
}

function Get-KitProblem($ErrorRecord) {
    $n = $ErrorRecord.Exception.Data['Problem']
    if ($n -is [int]) { return $n }
    return 0
}

# Run while waiting, so a window stays responsive during a copy: the installer sets it to
# WinForms' DoEvents. Deploy-Watch leaves it unset.
$script:WaitHook = $null

function Set-WaitHook([scriptblock]$Hook) {
    $script:WaitHook = $Hook
}

function Wait-Briefly([int]$Milliseconds) {
    if (-not $script:WaitHook) {
        Start-Sleep -Milliseconds $Milliseconds
        return
    }
    $until = (Get-Date).AddMilliseconds($Milliseconds)
    while ((Get-Date) -lt $until) {
        & $script:WaitHook
        Start-Sleep -Milliseconds 30
    }
}

function Wait-Until([scriptblock]$Condition, [int]$Seconds) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        if (& $Condition) { return $true }
        Wait-Briefly 250
    }
    return $false
}

function Get-SubFolder($Folder, [string]$Name) {
    $item = $Folder.Items() | Where-Object { $_.IsFolder -and $_.Name -eq $Name } | Select-Object -First 1
    if (-not $item) { throw (New-KitProblem $P_CANT_OPEN 'open' "Folder '$Name' not found on the watch.") }
    return $item.GetFolder
}

function Test-Unlocked([string]$Path) {
    try { [IO.File]::Open($Path, 'Open', 'Read', 'None').Close(); return $true } catch { return $false }
}

function Reset-Staging([string]$Staging) {
    New-Item -ItemType Directory -Force -Path $Staging | Out-Null
    Get-ChildItem -LiteralPath $Staging -Force | Remove-Item -Force -Recurse
}

# Waits for the one file arriving in the staging folder to finish, then returns its path, or
# $null on timeout.
function Wait-Staged([string]$Staging, [int]$Seconds) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    $lastSize = -1; $stable = 0
    while ((Get-Date) -lt $deadline) {
        Wait-Briefly 250
        $file = Get-ChildItem -LiteralPath $Staging -File | Select-Object -First 1
        if (-not $file) { continue }
        if ($file.Length -eq $lastSize -and $file.Length -gt 0 -and (Test-Unlocked $file.FullName)) { $stable++ } else { $stable = 0 }
        $lastSize = $file.Length
        if ($stable -ge 3) { return $file.FullName }
    }
    return $null
}

# Explorer may hide the extension in MTP item names, so match with or without it.
function Find-WatchFile($Folder, [string]$FileName) {
    $base = [IO.Path]::GetFileNameWithoutExtension($FileName)
    return $Folder.Items() | Where-Object { -not $_.IsFolder -and ($_.Name -ieq $FileName -or $_.Name -ieq $base) } |
        Select-Object -First 1
}

# The names of the portable devices Windows can see (phones, watches, cameras), not drives or
# files, for the installer's "I can see: ..." and its report.
function Get-DeviceNameList {
    return @($script:Shell.NameSpace(17).Items() | Where-Object { -not $_.IsFileSystem } | ForEach-Object { $_.Name })
}

# Every portable device whose first storage holds a GARMIN folder, whatever its name, as
# @{ Name; Storage; Garmin }. A device whose storage can't be opened is left out.
function Find-GarminDeviceList {
    $found = @()
    foreach ($device in @($script:Shell.NameSpace(17).Items() | Where-Object { -not $_.IsFileSystem })) {
        try {
            $storage = ($device.GetFolder.Items() | Select-Object -First 1).GetFolder
            if (-not $storage) { continue }
            $garmin = $storage.Items() | Where-Object { $_.IsFolder -and $_.Name -eq 'GARMIN' } | Select-Object -First 1
            if ($garmin) {
                $found += @{ Name = $device.Name; Storage = $storage; Garmin = $garmin.GetFolder }
            }
        } catch {
            continue
        }
    }
    return $found
}

# The watch's model from GARMIN\GarminDevice.xml, as @{ PartNumber; Description }, or $null if
# the file is missing or unreadable. Only the model is read: never the unit ID.
function Read-WatchModel($Garmin, [string]$Staging) {
    $file = Find-WatchFile $Garmin 'GarminDevice.xml'
    if (-not $file) { return $null }
    Reset-Staging $Staging
    $script:Shell.NameSpace($Staging).CopyHere($file, $MtpFlags)
    $local = Wait-Staged $Staging 30
    if (-not $local) { return $null }
    try {
        $xml = New-Object System.Xml.XmlDocument
        $xml.Load($local)
        $part = $xml.SelectSingleNode("//*[local-name()='Model']/*[local-name()='PartNumber']")
        $desc = $xml.SelectSingleNode("//*[local-name()='Model']/*[local-name()='Description']")
        if (-not $part) { return $null }
        return @{ PartNumber = $part.InnerText.Trim(); Description = if ($desc) { $desc.InnerText.Trim() } else { '' } }
    } catch {
        return $null
    } finally {
        Remove-Item -LiteralPath $Staging -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# Moves an earlier copy of the file (copied but not installed yet) off the watch, since MTP
# won't overwrite it. Returns the local path it was moved to, or $null if there was none.
function Move-OldCopy($Apps, [string]$FileName, [string]$Staging) {
    $old = Find-WatchFile $Apps $FileName
    if (-not $old) { return $null }
    Reset-Staging $Staging
    $script:Shell.NameSpace($Staging).MoveHere($old, $MtpFlags)
    $moved = Wait-Staged $Staging 120
    if (-not $moved -or -not (Wait-Until { -not (Find-WatchFile $Apps $FileName) } 60)) {
        throw (New-KitProblem $P_OLD_STUCK 'move aside' "Couldn't move the old $FileName off the watch. Delete it from GARMIN\Apps by hand and try again.")
    }
    return $moved
}

# Copies the file into GARMIN\Apps and checks the copy by hash, reading it back up to 3 times.
function Copy-ToWatch($Apps, [string]$Path, [string]$Staging) {
    $name = [IO.Path]::GetFileName($Path)
    $Apps.CopyHere($Path, $MtpFlags)
    if (-not (Wait-Until { Find-WatchFile $Apps $name } 120)) {
        throw (New-KitProblem $P_NOT_ARRIVED 'copy' 'The copy never showed up in GARMIN\Apps on the watch.')
    }
    $want = (Get-FileHash -LiteralPath $Path).Hash
    $ok = $false
    for ($try = 1; $try -le 3 -and -not $ok; $try++) {
        Reset-Staging $Staging
        $copy = Find-WatchFile $Apps $name
        if (-not $copy) {
            throw (New-KitProblem $P_NOT_ARRIVED 'check' 'The copy disappeared from GARMIN\Apps on the watch.')
        }
        $script:Shell.NameSpace($Staging).CopyHere($copy, $MtpFlags)
        $back = Wait-Staged $Staging 120
        if ($back -and (Get-FileHash -LiteralPath $back).Hash -eq $want) { $ok = $true } else { Wait-Briefly 2000 }
    }
    Remove-Item -LiteralPath $Staging -Recurse -Force -ErrorAction SilentlyContinue
    if (-not $ok) {
        throw (New-KitProblem $P_DAMAGED 'check' "The copy on the watch doesn't match $Path. Delete GARMIN\Apps\$name on the watch and try again.")
    }
}

# Logging works only into a file that already exists, so this creates an empty LogName in
# GARMIN\Apps\LOGS unless a file matching one of Patterns is there, making LOGS first if the watch
# has none. Returns 'exists', 'created' or 'failed'; a failure is never fatal.
function New-WatchLog($Apps, [string]$LogName, [string[]]$Patterns, [string]$Staging) {
    try {
        if (-not ($Apps.Items() | Where-Object { $_.IsFolder -and $_.Name -eq 'LOGS' })) {
            $Apps.NewFolder('LOGS')
            [void](Wait-Until { $Apps.Items() | Where-Object { $_.IsFolder -and $_.Name -eq 'LOGS' } } 30)
        }
        $logFolder = Get-SubFolder $Apps 'LOGS'
    } catch {
        return 'failed'
    }
    $logs = $logFolder.Items() | Where-Object { $name = $_.Name; $Patterns | Where-Object { $name -like $_ } }
    if ($logs) { return 'exists' }
    Reset-Staging $Staging
    $empty = Join-Path $Staging $LogName
    # One newline, not an empty file: MTP silently skips a zero-byte copy (VA5, 28 Nov 2026).
    [IO.File]::WriteAllBytes($empty, [byte[]]@(10))
    $logFolder.CopyHere($empty, $MtpFlags)
    $base = [IO.Path]::GetFileNameWithoutExtension($LogName)
    $made = Wait-Until { $logFolder.Items() | Where-Object { $_.Name -like "$base*" } } 30
    Remove-Item -LiteralPath $Staging -Recurse -Force -ErrorAction SilentlyContinue
    if ($made) { return 'created' }
    return 'failed'
}

# The store installs of the glance app on the watch (store-log-name), by their generated names
# (GBQA5923). The watch gives a store install an 8-character name of its own, not Tally.prg's, so
# each settings file is read for the glance app's keys (Kit.psm1's Test-StoreTallySettings, which
# the caller imports).
function Find-StoreTallyList($Apps, [string]$Staging) {
    $settings = $Apps.Items() | Where-Object { $_.IsFolder -and $_.Name -eq 'SETTINGS' } | Select-Object -First 1
    if (-not $settings) { return @() }
    $found = @()
    foreach ($item in @($settings.GetFolder.Items() | Where-Object { -not $_.IsFolder })) {
        $base = [IO.Path]::GetFileNameWithoutExtension($item.Name)
        Reset-Staging $Staging
        $script:Shell.NameSpace($Staging).CopyHere($item, $MtpFlags)
        $path = Wait-Staged $Staging 30
        if (-not $path) { Write-Host "  ! Couldn't read SETTINGS\$($item.Name) to see whether it's PointTally's" }
        elseif (Test-StoreTallySettings $base ([IO.File]::ReadAllBytes($path))) { $found += $base.ToUpper() }
    }
    Remove-Item -LiteralPath $Staging -Recurse -Force -ErrorAction SilentlyContinue
    return $found
}

Export-ModuleMember -Function Set-WaitHook, New-KitProblem, Get-KitProblem, Wait-Until, Get-SubFolder, Find-WatchFile,
    Get-DeviceNameList, Find-GarminDeviceList, Read-WatchModel, Move-OldCopy, Copy-ToWatch, New-WatchLog,
    Find-StoreTallyList
