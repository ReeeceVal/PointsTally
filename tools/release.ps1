<#
.SYNOPSIS
    Releases the next version of the apps (ROADMAP #046): opens its PR, then tags it once merged.

.DESCRIPTION
    The version lives only in shared/source/Version.mc (tools/version.py reads it). A release
    is two steps, because nothing is ever pushed to main:

      1. Release.cmd -Beta (or -Final) works out the next version from origin/main, sets it in
         Version.mc and the README on a release/v<version> branch in a temporary worktree,
         commits, pushes and opens the PR. You merge it as usual.
      2. Release.cmd -Tag, after the merge, tags the commit on main that last changed
         Version.mc v<version> and pushes the tag. Build-Kit.cmd builds only from a tagged
         release. Merge the release PR before anything else that touches Version.mc.

    Until the store release (#021) every release is a beta of 1.0.0: -Beta gives 1.0.0-b2 after
    1.0.0-b1. From a plain version, -Beta needs -Patch, -Minor or -Major to say what its betas
    lead to (1.0.0 -Minor gives 1.1.0-b1). -Final drops the beta (1.0.0-b3 gives 1.0.0), and is
    refused before the store. -DryRun stops after the commit and removes it again.

.EXAMPLE
    ./Release.cmd -Beta
    ./Release.cmd -Tag
    ./Release.cmd -Beta -Minor -DryRun
#>
param(
    [switch]$Beta,
    [switch]$Final,
    [switch]$Patch,
    [switch]$Minor,
    [switch]$Major,
    [switch]$Tag,
    [switch]$DryRun
)

$Root = git rev-parse --show-toplevel
if ($LASTEXITCODE -ne 0) {
    exit 1
}
Set-Location $Root

#! Prints a message in red and stops the script.
function Stop-Release([string]$Message) {
    Write-Host $Message -ForegroundColor Red
    exit 1
}

#! The version in Version.mc as origin/main has it.
function Get-MainVersion {
    $source = (git show origin/main:shared/source/Version.mc) -join "`n"
    if ($source -match 'const\s+VERSION\s*=\s*"([^"]+)"') { return $Matches[1] }
    Stop-Release "origin/main's shared/source/Version.mc has no VERSION constant."
}

git fetch --quiet origin main --tags
if ($LASTEXITCODE -ne 0) {
    exit 1
}

# --- Step 2: tag the merged release -----------------------------------------------------------

if ($Tag) {
    $version = Get-MainVersion
    $name = "v$version"
    if (git tag --list $name) {
        Stop-Release "$name is already tagged. Release the next version first: Release.cmd -Beta"
    }
    # The commit that set the version, not main's tip, which may have moved on since. (For
    # 1.0.0-b1 that is the commit that added Version.mc.)
    $sha = (git log -1 --format=%H origin/main -- shared/source/Version.mc).Trim()
    if (-not $sha) {
        Stop-Release 'No commit on origin/main sets shared/source/Version.mc.'
    }
    git tag -a $name $sha -m "PointTally $version"
    if ($LASTEXITCODE -ne 0) {
        exit 1
    }
    git push --quiet origin "refs/tags/$name"
    if ($LASTEXITCODE -ne 0) {
        git tag -d $name | Out-Null
        Stop-Release "Pushing $name was rejected (see above). The local tag was removed."
    }
    Write-Host "Tagged $($sha.Substring(0, 7)) as $name and pushed the tag." -ForegroundColor Green
    Write-Host "To build the friends' kit from it: git checkout $name, then Build-Kit.cmd"
    exit 0
}

# --- Step 1: open the release PR --------------------------------------------------------------

if ($Beta -eq $Final) {
    Stop-Release 'Say which release: -Beta (the next beta) or -Final (the release of the current beta). Or -Tag after merging.'
}
$parts = @(@('-Patch', $Patch), @('-Minor', $Minor), @('-Major', $Major) | Where-Object { $_[1] })
if ($parts.Count -gt 1 -or ($Final -and $parts.Count)) {
    Stop-Release 'Give at most one of -Patch, -Minor and -Major, and only with -Beta.'
}

$current = Get-MainVersion
$nextArgs = @('next')
if ($Beta) { $nextArgs += '--beta' }
if ($Final) { $nextArgs += '--final' }
if ($parts.Count) { $nextArgs += '--' + $parts[0][0].Substring(1).ToLower() }

$branch = ''
$dir = Join-Path $Root ".claude/worktrees/release-$([guid]::NewGuid().ToString('n').Substring(0, 8))"
git worktree add --quiet --detach $dir origin/main
if ($LASTEXITCODE -ne 0) {
    exit 1
}

#! Removes the worktree (and the branch, once made).
function Remove-ReleaseWorktree {
    Set-Location $Root
    git worktree remove --force $dir
    if ($branch) { git branch -D $branch | Out-Null }
}

#! Undoes the worktree after a failure, and stops.
function Undo-Release([string]$Message) {
    Remove-ReleaseWorktree
    Stop-Release "$Message`nNothing was pushed."
}

$next = "$(py "$dir/tools/version.py" @nextArgs)".Trim()
if ($LASTEXITCODE -ne 0 -or -not $next) {
    Undo-Release "Can't release from $current (see above)."
}
py "$dir/tools/version.py" set $next | Out-Null
py "$dir/tools/version.py" check
if ($LASTEXITCODE -ne 0) {
    Undo-Release "$next breaks the version rules (see above)."
}
$branch = "release/v$next"
git show-ref --verify --quiet "refs/heads/$branch"
if ($LASTEXITCODE -eq 0) {
    $branch = ''
    Undo-Release "Branch release/v$next already exists here. Delete it first: git branch -D release/v$next"
}
git -C $dir switch --quiet -c $branch
Write-Host "Releasing $current -> $next" -ForegroundColor Cyan

# Commit (the commit-msg hook checks it) and push (the pre-push hook runs the repo checks).
$header = "build(release): set the version to $next"
$body = "Release $next of the glance app, the widget and the field (ROADMAP #046). After merging,`n" +
    "run Release.cmd -Tag to tag it v$next."
git -C $dir add -- shared/source/Version.mc README.md
git -C $dir commit --quiet -m $header -m $body
if ($LASTEXITCODE -ne 0) {
    Undo-Release 'The commit was rejected (see above).'
}
if ($DryRun) {
    git -C $dir show --stat --format='%B'
    Remove-ReleaseWorktree
    Write-Host "Dry run: the commit for $next passed the hooks. Nothing was pushed." -ForegroundColor Green
    exit 0
}
git -C $dir push --quiet -u origin $branch
if ($LASTEXITCODE -ne 0) {
    Undo-Release 'The push was rejected (see above).'
}

# From here the branch is on GitHub, so a failure keeps the worktree to finish by hand.
Set-Location $dir
$prBody = "$body`n`nREADME: the Current release line now says $next."
$url = gh pr create --base main --head $branch --title $header --body $prBody
if ($LASTEXITCODE -ne 0) {
    Stop-Release "Pushed $branch, but gh pr create failed. Finish in ${dir}: gh pr create --fill"
}
Remove-ReleaseWorktree
Write-Host "PR: $url" -ForegroundColor Green
Write-Host "Merge it when CI is green (gh pr merge $url --squash --delete-branch), then: Release.cmd -Tag"
