<#
Tests for the friends' kit installer's logic (tools\kit\Kit.psm1, ROADMAP #042): matching a
watch to a kit model, the "was it unzipped?" check, the report's user-name masking, the problem
screens' words, and models.json against the glance app's and the widget's manifests. No watch and no window:
the window is checked by hand with install.ps1 -Show.

    powershell -NoProfile -File tools\kit\test_kit.ps1

Runs in Windows PowerShell 5.1 and in pwsh (CI). Exit code 0 means every test passed.
#>
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module (Join-Path $PSScriptRoot 'Kit.psm1') -Force
$Models = @(Read-KitModelList (Join-Path $PSScriptRoot 'models.json'))
$script:Failures = 0
$script:Count = 0

function Test-That([string]$Name, [scriptblock]$Check) {
    $script:Count++
    try {
        $result = & $Check
        if ($result -ne $true) { throw "got $result" }
    } catch {
        $script:Failures++
        Write-Host "FAIL $Name : $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Get-ModelId($Model) {
    if ($Model) { return $Model.id }
    return '(none)'
}

# --- Matching a watch to a model ---------------------------------------------------------------

Test-That 'model: a part number picks its model' {
    (Get-ModelId (Find-KitModel $Models '006-B4426-00' @('anything'))) -eq 'vivoactive5'
}
Test-That 'model: a part number matches in any case' {
    (Get-ModelId (Find-KitModel $Models '006-b4433-00' @())) -eq 'fr165m'
}
Test-That 'model: every fenix 7X part number is the fenix 7X' {
    @('006-B3907-00', '006-B3910-00', '006-B4135-00', '006-B4341-00' | Where-Object {
        (Get-ModelId (Find-KitModel $Models $_ @())) -ne 'fenix7x' }).Count -eq 0
}
Test-That 'model: the fenix 7X Pro is not the fenix 7X, by part number' {
    $null -eq (Find-KitModel $Models '006-B4376-00' @("f$([char]0x113)nix 7X"))
}
Test-That 'model: an unknown part number is unsupported, whatever the name says' {
    $null -eq (Find-KitModel $Models '006-B9999-00' @('Forerunner 165'))
}
Test-That 'model: without a part number, the exact name picks it' {
    (Get-ModelId (Find-KitModel $Models '' @('', "f$([char]0x113)nix 7X"))) -eq 'fenix7x'
}
Test-That 'model: without a part number, a longer name is not a match' {
    $null -eq (Find-KitModel $Models '' @("f$([char]0x113)nix 7X Pro", 'Forerunner 165 Music Pro'))
}
Test-That 'model: the Music is told apart from the plain 165 by name' {
    (Get-ModelId (Find-KitModel $Models $null @('Forerunner 165 Music'))) -eq 'fr165m'
}
Test-That 'model: a phone is not a watch' {
    $null -eq (Find-KitModel $Models '' @('iPhone'))
}

# --- Was it unzipped? -------------------------------------------------------------------------

$kit = Join-Path ([IO.Path]::GetTempPath()) ("tally-kit-test-" + [guid]::NewGuid().ToString('n'))
New-Item -ItemType Directory -Force (Join-Path $kit 'kit'), (Join-Path $kit 'watches') | Out-Null
Set-Content -LiteralPath (Join-Path $kit 'kit\models.json') -Value '{}'
try {
    Test-That 'unzipped: a full kit folder is unzipped' { Test-KitUnzipped $kit }
    Test-That "unzipped: Explorer's temporary copy from inside a zip is not" {
        -not (Test-KitUnzipped 'C:\Users\x\AppData\Local\Temp\Temp1_Tally-kit-2026-10-23-abc.zip\Tally-kit')
    }
    Remove-Item -LiteralPath (Join-Path $kit 'watches')
    Test-That 'unzipped: a kit without its watches folder is not' { -not (Test-KitUnzipped $kit) }
} finally {
    Remove-Item -LiteralPath $kit -Recurse -Force
}

# --- The report -------------------------------------------------------------------------------

$report = Format-InstallReport @{
    'Problem' = 7; 'Step' = 'copy'; 'Kit version' = '1.0.0-b1'
    'What Windows can see' = @('vivoactive 5', 'iPhone')
    'Error' = 'Could not find C:\Users\Jo.Smith\AppData\Local\Temp\x and c:\users\JO.SMITH\Desktop'
} 'Jo.Smith'
Test-That 'report: the user name is masked in every path, in any case' {
    $report -notmatch 'Jo\.Smith' -and ([regex]::Matches($report, '%USERNAME%')).Count -eq 2
}
Test-That 'report: it carries the problem, step, version and what Windows saw' {
    $report -match 'Problem: 7' -and $report -match 'Step: copy' -and $report -match 'Kit version: 1.0.0-b1' -and
        $report -match 'What Windows can see: vivoactive 5; iPhone'
}
Test-That 'report: a missing fact says so' { $report -match 'Watch model read: \(none\)' }

# --- The kit's version (#046) -----------------------------------------------------------------

Test-That 'version: a release tag names the kit by the version' {
    (Get-KitVersion '1.0.0-b2' 'abc1234' @('v1.0.0-b2')) -eq '1.0.0-b2'
}
Test-That 'version: an untagged commit is refused' {
    $null -eq (Get-KitVersion '1.0.0-b2' 'abc1234' @('v1.0.0-b1')) -and $null -eq (Get-KitVersion '1.0.0-b2' 'abc1234' @())
}
Test-That 'version: a draft adds the commit and DRAFT' {
    (Get-KitVersion '1.0.0-b2' 'abc1234' @() -Draft) -eq '1.0.0-b2-abc1234-DRAFT'
}

# --- The problem screens' words ---------------------------------------------------------------

Test-That 'problems: 1 to 11 each have a headline and one to three steps' {
    @(1..11 | Where-Object {
        $p = Get-Problem $_
        -not $p.Headline -or $p.Steps.Count -lt 1 -or $p.Steps.Count -gt 3 }).Count -eq 0
}
Test-That 'problems: no technical words on screen' {
    $words = @(1..11 | ForEach-Object { $p = Get-Problem $_; $p.Headline; $p.Steps }) + $StillStuck
    @($words | Where-Object { $_ -match '\b(MTP|device|exception|path|PowerShell|error)\b' }).Count -eq 0
}
Test-That 'problems: an unknown number is problem 10' {
    (Get-Problem 42).Headline -eq (Get-Problem 10).Headline
}
Test-That 'problems: Install-Tally.cmd shows problems 1, 9 and 11 in the same words' {
    $cmd = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Install-Tally.cmd') -Raw
    $words = @((Get-Problem 1).Steps[1]) + (Get-Problem 9).Headline + (Get-Problem 9).Steps +
        (Get-Problem 11).Headline + (Get-Problem 11).Steps
    @($words | Where-Object { -not $cmd.Contains($_) }).Count -eq 0
}

# --- A locked PC ------------------------------------------------------------------------------

# Constrained Language Mode, as a school's or employer's policy sets it: install.ps1 must stop
# with exit code 11 before anything prints an error (on 24 Oct its -ReportDir default did).
Test-That 'locked: install.ps1 exits 11 under Constrained Language Mode, printing nothing' {
    $exe = (Get-Process -Id $PID).Path
    $installer = Join-Path $PSScriptRoot 'install.ps1'
    $out = @(& $exe -NoProfile -NonInteractive -Command ("`$ExecutionContext.SessionState.LanguageMode = 'ConstrainedLanguage'; " +
        "& '$installer' -ReportDir '$([IO.Path]::GetTempPath())'; exit `$LASTEXITCODE") 2>&1)
    if ($LASTEXITCODE -ne 11) { return "exit code $LASTEXITCODE" }
    if ($out.Count) { return "printed: $($out -join ' ')" }
    $true
}

# --- models.json -------------------------------------------------------------------------------

# Listed on the store but deliberately not in the kit (store-watch-list).
$StoreOnly = @('vivoactive6')
foreach ($project in 'glance', 'widget') {
    $manifest = [xml](Get-Content -LiteralPath (Join-Path $Root "apps\$project\manifest.xml") -Raw)
    $products = @($manifest.GetElementsByTagName('iq:product') | ForEach-Object { $_.GetAttribute('id') } |
        Where-Object { $_ -notin $StoreOnly })
    Test-That "models: the kit's $project models are exactly that app's products, less the store-only ones" {
        $ids = @($Models | Where-Object { (Get-KitApp $_).Project -eq $project } | ForEach-Object { $_.id })
        -not (Compare-Object ($ids | Sort-Object) ($products | Sort-Object))
    }
}
Test-That 'models: each has a name, a folder, an app, part numbers, names and a glance step' {
    @($Models | Where-Object { -not ($_.name -and $_.folder -and $_.app -in 'glance', 'widget' -and $_.partNumbers.Count -and
        $_.mtpNames.Count -and $_.glanceStep) }).Count -eq 0
}
Test-That 'models: the widget gets TallyWidget.prg and its own log, the glance app Tally.prg' {
    $va4 = Get-KitApp ($Models | Where-Object { $_.id -eq 'vivoactive4' })
    $va5 = Get-KitApp ($Models | Where-Object { $_.id -eq 'vivoactive5' })
    $va4.Prg -eq 'TallyWidget.prg' -and $va4.Log -eq 'TALLYWIDGET.TXT' -and $va5.Prg -eq 'Tally.prg' -and
        $va5.LogPatterns -contains 'ReconSpike*' -and $va4.Name -eq 'PointTally Widget' -and $va5.Name -eq 'Tally'
}
# Build-Kit finds each build by the app's default watch, which sim.ps1 (and deploy_watch.ps1) also
# hold: "$DefaultDevice = if (<widget>) { '<its>' } else { '<the glance app's>' }".
foreach ($script in 'sim.ps1', 'deploy_watch.ps1') {
    Test-That "models: each app's default watch is the one $script builds into bin\" {
        $text = Get-Content -LiteralPath (Join-Path $Root "tools\$script") -Raw
        $m = [regex]::Match($text, "(?i)\`$DefaultDevice = if \([^)]*widget[^)]*\) \{ '(\w+)' \} else \{ '(\w+)' \}")
        $widget = Get-KitApp ($Models | Where-Object { $_.app -eq 'widget' } | Select-Object -First 1)
        $glance = Get-KitApp ($Models | Where-Object { $_.app -eq 'glance' } | Select-Object -First 1)
        $m.Success -and $m.Groups[1].Value -eq $widget.DefaultDevice -and $m.Groups[2].Value -eq $glance.DefaultDevice
    }
}
Test-That 'model: a vivoactive 4S part number picks the 4S, not the 4' {
    (Get-ModelId (Find-KitModel $Models '006-B3387-00' @('vivoactive 4'))) -eq 'vivoactive4s'
}
Test-That 'models: no part number or name belongs to two models' {
    $parts = @($Models | ForEach-Object { $_.partNumbers })
    $names = @($Models | ForEach-Object { $_.mtpNames | ForEach-Object { $_.ToLowerInvariant() } })
    ($parts | Select-Object -Unique).Count -eq $parts.Count -and ($names | Select-Object -Unique).Count -eq $names.Count
}
$devices = if ($env:APPDATA) { Join-Path $env:APPDATA 'Garmin\ConnectIQ\Devices' } else { '' }
if ($devices -and (Test-Path -LiteralPath $devices)) {
    Test-That 'models: the part numbers are the SDK''s' {
        @($Models | Where-Object {
            $sdk = Get-Content -LiteralPath (Join-Path $devices "$($_.id)\compiler.json") -Raw -Encoding UTF8 | ConvertFrom-Json
            Compare-Object @($_.partNumbers | Sort-Object) @($sdk.partNumbers | ForEach-Object { $_.number } | Sort-Object)
        }).Count -eq 0
    }
}

# --- A store install, found by its settings (store-log-name) -------------------------------------

# A .SET as the watch writes it: binary, with the property keys as ASCII among it.
function New-SetFileContent([string[]]$Keys) {
    return [byte[]](@(0, 1, 2) + ($Keys | ForEach-Object { [Text.Encoding]::ASCII.GetBytes($_) + @(0, 7) }))
}
$tallyKeys = 'birthYear', 'weeklyGoal', 'stepAlerts', 'maxHrOverrideOn'
Test-That 'store: a generated name holding the glance app''s keys is a store install' {
    Test-StoreTallySetting 'GBQA5923' (New-SetFileContent $tallyKeys)
}
Test-That 'store: the field''s settings are not' {
    -not (Test-StoreTallySetting 'F25E2033' (New-SetFileContent 'maxHrOverride', 'birthYear', 'birthMonth'))
}
Test-That 'store: the kit''s own copy is not, though its keys match' {
    -not (Test-StoreTallySetting 'ReconSpike' (New-SetFileContent $tallyKeys)) -and
        -not (Test-StoreTallySetting 'tally' (New-SetFileContent $tallyKeys))
}
Test-That 'store: the API test build is not, though its keys match (dev-channel)' {
    -not (Test-StoreTallySetting 'TallyApi' (New-SetFileContent $tallyKeys))
}
Test-That 'store: an empty file is not' { -not (Test-StoreTallySetting 'GBQA5923' ([byte[]]@())) }

Write-Host "$($script:Count - $script:Failures) of $($script:Count) kit tests passed."
if ($script:Failures) { exit 1 }
exit 0
