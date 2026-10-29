<#
.SYNOPSIS
    Ships a docs-only change in one step: branch, commit, push and open the PR. You merge it.

.DESCRIPTION
    Takes the uncommitted documentation changes in this checkout (Markdown files and anything
    under docs/; tools/ci/changes.py decides) and puts them on a new docs/<slug> branch made
    from the latest origin/main, in a temporary worktree. It commits them as "docs: <subject>"
    (the hooks check it), pushes and opens a PR. A docs-only PR skips the simulator job, so CI
    is green in well under a minute; then squash-merge it as usual.

    What it ships:
      - if something is staged, exactly the staged changes, and all of them must be docs;
      - otherwise every changed or new docs file. Other changes stay where they are.

    Afterwards the shipped files are reset in this checkout (they live on the branch now), so
    "git pull --ff-only" brings them back once the PR merges. -KeepLocal leaves them alone.
    If anything fails before the push, nothing here is touched. -DryRun stops after the commit,
    shows it, and removes it again without pushing.

.EXAMPLE
    ./Ship-Docs.cmd spec-pace-line "write the spec for the pace line [pace-line]"
    ./Ship-Docs.cmd spec-033 "write the spec for the cut-down field" -Scope field
    ./Ship-Docs.cmd vision-typos "fix typos in the vision" -DryRun
#>
param(
    [Parameter(Mandatory = $true, Position = 0)] [string]$Slug,
    [Parameter(Mandatory = $true, Position = 1)] [string]$Subject,
    [string]$Scope,
    [string]$Body,
    [switch]$KeepLocal,
    [switch]$DryRun
)

$Root = git rev-parse --show-toplevel
if ($LASTEXITCODE -ne 0) {
    exit 1
}
Set-Location $Root
$Tools = $PSScriptRoot

#! Prints a message in red and stops the script.
function Stop-Ship([string]$Message) {
    Write-Host $Message -ForegroundColor Red
    exit 1
}

#! Runs git with quoted paths turned off and returns the non-empty output lines.
function Get-GitLine([string[]]$GitArgs) {
    @(git -c core.quotepath=off @GitArgs | Where-Object { $_ })
}

#! True when every path is documentation (tools/ci/changes.py).
function Test-DocsOnly([string[]]$Paths) {
    (py "$Tools/ci/changes.py" docs-only --paths @Paths) -eq 'true'
}

$branch = "docs/$Slug"
$header = if ($Scope) { "docs(${Scope}): $Subject" } else { "docs: $Subject" }
py "$Tools/ci/conventions.py" branch $branch
if ($LASTEXITCODE -ne 0) {
    exit 1
}
py "$Tools/ci/conventions.py" pr-title $header
if ($LASTEXITCODE -ne 0) {
    exit 1
}

# What to ship.
$staged = Get-GitLine @('diff', '--cached', '--name-only')
$untracked = @()
$stagedNew = @()
$leftBehind = @()
if ($staged.Count) {
    $paths = $staged
    $stagedNew = Get-GitLine @('diff', '--cached', '--name-only', '--diff-filter=A')
    if (-not (Test-DocsOnly $paths)) {
        Stop-Ship "Staged changes outside the docs (only *.md and docs/ ship this way):`n  $($paths -join "`n  ")`nUnstage them, or open a normal PR (CONTRIBUTING.md)."
    }
} else {
    $tracked = Get-GitLine @('diff', 'HEAD', '--name-only')
    $new = Get-GitLine @('ls-files', '--others', '--exclude-standard')
    $trackedDocs = @($tracked | Where-Object { Test-DocsOnly @($_) })
    $untracked = @($new | Where-Object { Test-DocsOnly @($_) })
    $paths = @($trackedDocs) + @($untracked)
    $leftBehind = @(@($tracked) + @($new) | Where-Object { $paths -notcontains $_ })
}
if (-not $paths.Count) {
    Stop-Ship 'No documentation changes to ship (only *.md and docs/ count).'
}
Write-Host "Shipping $($paths.Count) file(s) as '$header':" -ForegroundColor Cyan
$paths | ForEach-Object { Write-Host "  $_" }
if ($leftBehind.Count) {
    Write-Host 'Left here, not docs:' -ForegroundColor Yellow
    $leftBehind | ForEach-Object { Write-Host "  $_" }
}

# A fresh branch from origin/main, in a throwaway worktree.
git fetch --quiet origin main
if ($LASTEXITCODE -ne 0) {
    exit 1
}
git show-ref --verify --quiet "refs/heads/$branch"
if ($LASTEXITCODE -eq 0) {
    Stop-Ship "Branch $branch already exists. Pick another slug, or delete it: git branch -D $branch"
}
$dir = Join-Path $Root ".claude/worktrees/docs-$Slug"
if (Test-Path $dir) {
    Stop-Ship "$dir already exists. Pick another slug."
}
git worktree add --quiet --no-track -b $branch $dir origin/main
if ($LASTEXITCODE -ne 0) {
    exit 1
}
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) "ship-docs-$Slug"
New-Item -ItemType Directory -Force $tmp | Out-Null

#! Removes the worktree, its branch and the temporary files.
function Remove-ShipWorktree {
    Set-Location $Root
    git worktree remove --force $dir
    git branch -D $branch | Out-Null
    Remove-Item -Recurse -Force $tmp
}

#! Undoes the worktree after a failure, and stops.
function Undo-Ship([string]$Message) {
    Remove-ShipWorktree
    Stop-Ship "$Message`nNothing was pushed, and this checkout is unchanged."
}

# Move the changes across. A patch applied three-way rather than a copy, so a checkout that is
# behind origin/main doesn't overwrite newer text.
$trackedPaths = @($paths | Where-Object { $untracked -notcontains $_ })
if ($trackedPaths.Count) {
    $patch = Join-Path $tmp 'changes.patch'
    $diffFrom = if ($staged.Count) { '--cached' } else { 'HEAD' }
    git diff $diffFrom --binary "--output=$patch" -- @trackedPaths
    git -C $dir apply --3way $patch
    if ($LASTEXITCODE -ne 0) {
        Undo-Ship 'The changes conflict with origin/main. Pull first (git pull --ff-only), then try again.'
    }
}
foreach ($path in $untracked) {
    $target = Join-Path $dir $path
    if (Test-Path $target) {
        Undo-Ship "$path is new here but already exists on origin/main. Pull first, then try again."
    }
    New-Item -ItemType Directory -Force (Split-Path -Parent $target) | Out-Null
    Copy-Item -LiteralPath (Join-Path $Root $path) -Destination $target
}
git -C $dir add -A -- @paths

# Commit (the commit-msg hook checks it) and push (the pre-push hook runs the repo checks).
$message = Join-Path $tmp 'message.txt'
$text = if ($Body) { "$header`n`n$Body`n" } else { "$header`n" }
[System.IO.File]::WriteAllText($message, $text)
git -C $dir commit --quiet -F $message
if ($LASTEXITCODE -ne 0) {
    Undo-Ship 'The commit was rejected (see above).'
}
if ($DryRun) {
    git -C $dir show --stat --format='%B'
    Remove-ShipWorktree
    Write-Host 'Dry run: the commit passed the hooks. Nothing was pushed, and this checkout is unchanged.' -ForegroundColor Green
    exit 0
}
git -C $dir push --quiet -u origin $branch
if ($LASTEXITCODE -ne 0) {
    Undo-Ship 'The push was rejected (see above).'
}

# From here the branch is on GitHub, so a failure keeps the worktree to finish by hand.
Set-Location $dir
$prBody = "Docs only, shipped with ``Ship-Docs.cmd``. CI skips the simulator and PowerShell jobs.`n`n" +
    (($paths | ForEach-Object { "- ``$_``" }) -join "`n")
if ($Body) {
    $prBody = "$Body`n`n$prBody"
}
$url = gh pr create --base main --head $branch --title $header --body $prBody
if ($LASTEXITCODE -ne 0) {
    Stop-Ship "Pushed $branch, but gh pr create failed. Finish in ${dir}: gh pr create --fill"
}

# Tidy up: the worktree and local branch aren't needed, the remote branch is the PR.
Remove-ShipWorktree
if ($KeepLocal) {
    Write-Host 'Local copies kept (-KeepLocal). Reset them before pulling, or the pull will refuse.'
} else {
    $existing = @($trackedPaths | Where-Object { $stagedNew -notcontains $_ })
    if ($existing.Count) {
        git restore --source=HEAD --staged --worktree -- @existing
    }
    if ($stagedNew.Count) {
        git rm --quiet --force -- @stagedNew
    }
    foreach ($path in $untracked) {
        Remove-Item -LiteralPath (Join-Path $Root $path)
    }
    Write-Host 'Shipped files reset here; git pull --ff-only brings them back once the PR merges.'
}
Write-Host "PR: $url" -ForegroundColor Green
Write-Host "When CI is green (under a minute): gh pr merge $url --squash"
