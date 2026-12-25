<#
.SYNOPSIS
    Approves the glance app's screens from this branch's latest CI run, in one step (ROADMAP #045).

.DESCRIPTION
    The screens can only be captured in CI's Linux container, so a UI change always gets one red
    Screens result. This takes it from there: it finds the CI run for this branch's HEAD, downloads
    its screens artifacts with gh (the VA5's, and the other watches' sets, store-screens), lists
    what changed (tools/screens/compare.py), opens each changed set's contact sheet, and after a
    yes runs tools/screens/approve.py for each and commits the approved screens and the
    README's hero strip. It doesn't push: look at the commit, then push it yourself.

    The run must be for HEAD, so the images match the code being approved. -Run takes another run
    on purpose. Agents look at contact.png and the -diff.png images, then pass -Yes.

.EXAMPLE
    ./Approve-Screens.cmd
    ./Approve-Screens.cmd -Yes -NoOpen
    ./Approve-Screens.cmd -Run 38449354072
#>
param(
    [long]$Run = 0,
    [switch]$Yes,
    [switch]$NoOpen,
    # The roadmap ID for the commit subject, a legacy number (045) or a name (pace-line); by
    # default the last one in this branch's commits.
    [string]$Roadmap = ''
)

$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root
$NewDir = 'tools/screens/bin/new'

#! Writes a red message and stops with exit code 1.
function Stop-WithError([string]$Message) {
    Write-Host $Message -ForegroundColor Red
    exit 1
}

$local = git rev-parse --abbrev-ref HEAD
if ($local -eq 'main') {
    Stop-WithError 'On main: run this on the branch whose screens changed.'
}
$branch = py tools/ci/conventions.py remote-branch $local
$head = git rev-parse HEAD

if ($Run -eq 0) {
    $runs = gh run list --branch $branch --workflow ci.yml --limit 20 --json 'databaseId,headSha,status,conclusion,displayTitle' | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0) {
        Stop-WithError 'gh could not list the CI runs. Is gh logged in (gh auth status)?'
    }
    # A many-watches run (ci.yml's run-name) checks only Weekly Points, never these screens.
    $mine = @($runs | Where-Object { $_.headSha -eq $head -and $_.displayTitle -notlike 'Many watches*' })
    if (-not $mine) {
        Stop-WithError "No CI run for HEAD ($($head.Substring(0, 7))) on $branch. Push it and let CI finish, or pass -Run."
    }
    $latest = $mine[0]
    if ($latest.status -ne 'completed') {
        Stop-WithError "CI run $($latest.databaseId) for HEAD is still $($latest.status). Wait for it: gh run watch $($latest.databaseId)"
    }
    if ($latest.conclusion -eq 'success') {
        Write-Host "CI run $($latest.databaseId) passed: the screens match the approved ones. Nothing to approve." -ForegroundColor Green
        exit 0
    }
    $Run = $latest.databaseId
}

if (Test-Path $NewDir) {
    Remove-Item -Recurse -Force $NewDir
}
# The VA5's screens come from the glance job, the other watches' from the Screens tour job, each
# in its own folder and only when its tour differed (store-screens).
$found = $false
foreach ($artifact in 'screens', 'screens-watches') {
    gh run download $Run --name $artifact --dir $NewDir 2>$null
    if ($LASTEXITCODE -eq 0) {
        $found = $true
    }
}
if (-not $found) {
    Stop-WithError "Run $Run has no screens artifact. The run failed before the capture: read its log (gh run view $Run --log-failed)."
}

# A set per folder with a screens.csv: the VA5's in $NewDir itself, any other watch's in
# $NewDir\<watch> (tools/screens/compare.py's SETS).
$sets = @()
if (Test-Path (Join-Path $NewDir 'screens.csv')) {
    $sets += [pscustomobject]@{ Device = 'vivoactive5'; Dir = $NewDir }
}
foreach ($folder in Get-ChildItem -Directory $NewDir) {
    if (Test-Path (Join-Path $folder.FullName 'screens.csv')) {
        $sets += [pscustomobject]@{ Device = $folder.Name; Dir = "$NewDir/$($folder.Name)" }
    }
    # A tour that didn't finish (tools/ci/screen_sets.py) is a failure, not a change: approving
    # its partial set would delete the approved screens it missed.
    $marker = Join-Path $folder.FullName 'INCOMPLETE.txt'
    if (Test-Path $marker) {
        Stop-WithError "The $($folder.Name) screens tour didn't finish in run $Run ($((Get-Content $marker -Raw).Trim())). Nothing approved: fix it and run CI again."
    }
}

Write-Host "Screens from CI run $Run`:" -ForegroundColor Cyan
$changed = @()
foreach ($set in $sets) {
    py tools/screens/compare.py --device $set.Device --new $set.Dir
    if ($LASTEXITCODE -ne 0) {
        $changed += $set
    }
}
if (-not $changed) {
    Write-Host 'They already match the approved screens. Nothing to approve.' -ForegroundColor Green
    exit 0
}
Write-Host "Side-by-side images: $NewDir\[<watch>\]<screen>-diff.png (approved | new | changes in red)."
if (-not $NoOpen) {
    foreach ($set in $changed) {
        Invoke-Item (Join-Path $set.Dir 'contact.png')
    }
}

if (-not $Yes) {
    $answer = Read-Host 'Approve these screens? [y/N]'
    if ($answer -notmatch '^[yY]') {
        Write-Host 'Not approved. Nothing changed.'
        exit 1
    }
}

foreach ($set in $changed) {
    py tools/screens/approve.py --device $set.Device --new $set.Dir
    if ($LASTEXITCODE -ne 0) {
        Stop-WithError "approve.py failed for $($set.Device) (above)."
    }
}
git add tools/screens/approved docs/images/readme-hero.png
git diff --cached --quiet
if ($LASTEXITCODE -eq 0) {
    Write-Host 'Nothing to commit: the approved screens are unchanged.' -ForegroundColor Yellow
    exit 0
}

# A legacy item is tagged "(#045)" at the end of a subject, a named one "[pace-line]" (#053).
$tag = ''
if ($Roadmap -match '^\d+$') {
    $tag = '(#{0:D3})' -f [int]$Roadmap
} elseif ($Roadmap) {
    $tag = "[$Roadmap]"
} else {
    $subjects = git log origin/main..HEAD --format=%s
    foreach ($subject in $subjects) {
        if ($subject -match '(\(#\d{3}\)|\[[a-z0-9-]+\])$') {
            $tag = $Matches[1]
            break
        }
    }
}
$subject = 'test(glance): approve the screens'
if ($tag) {
    $subject += " $tag"
}
git commit --quiet -m $subject -m "From CI run $Run, after a look at the contact sheet and the diffs."
if ($LASTEXITCODE -ne 0) {
    Stop-WithError 'The commit failed (above).'
}
Write-Host "Committed: $subject. Push when ready." -ForegroundColor Green
