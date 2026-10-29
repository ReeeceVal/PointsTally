<#
.SYNOPSIS
    Builds the friends' kit zip (ROADMAP #042): the glance app, or PointTally Widget on a watch
    without glances (#052), for every watch in tools\kit\models.json, the installer, and the how-to.

.DESCRIPTION
    Writes dist\Tally-kit-<version>.zip (dist\ is gitignored), named by the apps' version (#046):

        Install-Tally.cmd
        How to install.html
        kit\install.ps1, Kit.psm1, Watch.psm1, models.json, version.txt
        watches\<model folder>\Tally.prg (or TallyWidget.prg)

    It refuses a dirty tree, a commit that isn't on origin/main, and one without its release tag
    (v<version>, from Release.cmd -Tag), so every kit is a release. -Draft builds anyway, for
    trying the kit out, and adds the commit and DRAFT to its name and version. Each .prg is signed with the developer key outside the repo, as every
    build is, so an update keeps a friend's data. The kit is checked for the programme's brand
    names and for anything personal before it is zipped.

.EXAMPLE
    ./Build-Kit.cmd
    ./Build-Kit.cmd -Draft
#>
param(
    [switch]$Draft
)
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Set-Location $Root
Import-Module (Join-Path $PSScriptRoot 'Kit.psm1') -Force

function Stop-Kit([string]$Message) {
    Write-Host "Build-Kit: $Message" -ForegroundColor Red
    exit 1
}

# --- Which commit ------------------------------------------------------------------------------

$dirty = @(git status --porcelain)
git fetch -q origin main
$merged = $false
if ($LASTEXITCODE -eq 0) {
    git merge-base --is-ancestor HEAD origin/main
    $merged = $LASTEXITCODE -eq 0
}
if (-not $Draft) {
    if ($dirty.Count) { Stop-Kit 'the tree has uncommitted changes. Commit or drop them, or use -Draft.' }
    if (-not $merged) { Stop-Kit "HEAD isn't on origin/main, so the kit wouldn't match a merged commit. Switch to main and pull, or use -Draft." }
}
$commit = (git rev-parse --short=7 HEAD).Trim()
# The apps' version (#046). A kit is a release: HEAD must carry its v<version> tag, which
# Release.cmd -Tag adds once the release PR is merged.
$appVersion = "$(py tools/version.py)".Trim()
if ($LASTEXITCODE -ne 0 -or -not $appVersion) { Stop-Kit "couldn't read the version from shared\source\Version.mc." }
$Version = Get-KitVersion $appVersion $commit @(git tag --points-at HEAD) -Draft:$Draft
if (-not $Version) { Stop-Kit "HEAD isn't tagged v$appVersion, so it isn't a release. Release it first (Release.cmd), or use -Draft." }
$Name = "Tally-kit-$Version"
Write-Host "Building $Name ..."

# --- Build each model --------------------------------------------------------------------------

$Models = @(Read-KitModelList (Join-Path $PSScriptRoot 'models.json'))
$dist = Join-Path $Root 'dist'
$stage = Join-Path $dist $Name
if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
New-Item -ItemType Directory -Force (Join-Path $stage 'kit'), (Join-Path $stage 'watches') | Out-Null

foreach ($m in $Models) {
    $app = Get-KitApp $m
    # sim.ps1 builds each app's default watch into bin\, and any other into bin\<device>\.
    $built = Join-Path $Root "apps\$($app.Project)\bin\$(if ($m.id -ne $app.DefaultDevice) { "$($m.id)\" })$($app.Prg)"
    # Gone before the build and there after it, so an earlier build is never shipped if the two
    # scripts ever disagree on where a build goes.
    if (Test-Path -LiteralPath $built) { Remove-Item -LiteralPath $built -Force }
    & (Join-Path $Root 'tools\sim.ps1') build -Project $app.Project -Device $m.id | Out-Host
    if ($LASTEXITCODE -ne 0) { Stop-Kit "the build for $($m.id) failed." }
    if (-not (Test-Path -LiteralPath $built)) { Stop-Kit "the build for $($m.id) isn't at $built." }
    $folder = Join-Path $stage "watches\$($m.folder)"
    New-Item -ItemType Directory -Force $folder | Out-Null
    Copy-Item -LiteralPath $built -Destination (Join-Path $folder $app.Prg)
}

# --- The installer and the how-to --------------------------------------------------------------

# CRLF whatever the checkout has: cmd.exe misreads labels in a file with LF line endings.
$cmd = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Install-Tally.cmd')) -replace "`r?`n", "`r`n"
[IO.File]::WriteAllText((Join-Path $stage 'Install-Tally.cmd'), $cmd)
foreach ($file in 'install.ps1', 'Kit.psm1', 'Watch.psm1', 'models.json') {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination (Join-Path $stage 'kit')
}
[IO.File]::WriteAllText((Join-Path $stage 'kit\version.txt'), "$Version`r`n")

$html = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'howto\how-to.html'), [Text.Encoding]::UTF8)
$html = $html.Replace('{{VERSION}}', $Version)
$html = $html.Replace('{{MODELS}}', (($Models | ForEach-Object { $_.name }) -join ', '))
$html = $html.Replace('{{STEP6}}', (($Models | ForEach-Object { "<li><b>$($_.name):</b> $($_.glanceStep)</li>" }) -join ''))
$pictures = @((Join-Path $PSScriptRoot 'howto'), (Join-Path $Root 'tools\screens\approved'))
foreach ($match in [regex]::Matches($html, '\{\{img:([^}]+)\}\}')) {
    $file = $pictures | ForEach-Object { Join-Path $_ $match.Groups[1].Value } | Where-Object { Test-Path -LiteralPath $_ } |
        Select-Object -First 1
    if (-not $file) { Stop-Kit "the how-to's picture $($match.Groups[1].Value) is missing. Run py tools\kit\capture_screens.py." }
    $data = 'data:image/png;base64,' + [Convert]::ToBase64String([IO.File]::ReadAllBytes($file))
    $html = $html.Replace($match.Value, $data)
}
if ($html -match '\{\{') { Stop-Kit 'the how-to still has a {{placeholder}}.' }
[IO.File]::WriteAllText((Join-Path $stage 'How to install.html'), $html, (New-Object Text.UTF8Encoding $false))

# --- Checks before zipping ---------------------------------------------------------------------

$brandWords = @(py -c "import sys; sys.path.insert(0, 'tools/ci'); import repo_checks; print('\n'.join(repo_checks.BRAND_WORDS))")
if ($LASTEXITCODE -ne 0 -or -not $brandWords) { Stop-Kit "couldn't read the brand words from tools\ci\repo_checks.py." }
$brandRe = '\b(' + (($brandWords | ForEach-Object { [regex]::Escape($_.Trim()) }) -join '|') + ')\b'
$files = @(Get-ChildItem -LiteralPath $stage -Recurse -File)
foreach ($f in $files) {
    if ($f.Extension -in '.cmd', '.ps1', '.psm1', '.json', '.txt', '.html') {
        if ([IO.File]::ReadAllText($f.FullName) -match $brandRe) { Stop-Kit "$($f.Name) names the programme." }
    }
}
$allowed = '^(Install-Tally\.cmd|How to install\.html|kit\\(install\.ps1|Kit\.psm1|Watch\.psm1|models\.json|version\.txt)|watches\\[^\\]+\\Tally(Widget)?\.prg)$'
foreach ($f in $files) {
    $relative = $f.FullName.Substring($stage.Length + 1)
    if ($relative -notmatch $allowed) { Stop-Kit "$relative isn't meant to be in the kit." }
}
foreach ($m in $Models) {
    $prg = Join-Path $stage "watches\$($m.folder)\$((Get-KitApp $m).Prg)"
    if (-not (Test-Path -LiteralPath $prg)) { Stop-Kit "the $($m.name) is missing its app." }
}
if (@($files | Where-Object { $_.Extension -eq '.prg' }).Count -ne $Models.Count) { Stop-Kit 'a watch has more than one app.' }

# --- Zip -------------------------------------------------------------------------------------

$zip = Join-Path $dist "$Name.zip"
if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
# Not Compress-Archive: in Windows PowerShell 5.1 it names entries with backslashes, which a
# Mac unzips as flat files called "watches\vivoactive 5\Tally.prg", breaking the by-hand route.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::Open($zip, 'Create')
try {
    foreach ($f in $files) {
        $entry = $f.FullName.Substring($stage.Length + 1).Replace('\', '/')
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $f.FullName, $entry, 'Optimal')
    }
} finally {
    $archive.Dispose()
}
Write-Host ''
Write-Host "Kit: $zip ($([math]::Round((Get-Item -LiteralPath $zip).Length / 1KB)) KB)" -ForegroundColor Green
Write-Host "Unzipped copy to try: $stage"
exit 0
