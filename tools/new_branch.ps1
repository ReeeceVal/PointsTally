<#
.SYNOPSIS
    Starts a <type>/<slug> branch from the latest origin/main, optionally in its own worktree.

.DESCRIPTION
    Without -Worktree it switches this checkout to the new branch. With -Worktree it creates
    .claude/worktrees/<type>-<slug>, which Claude Code agents can also enter (EnterWorktree with
    that path). The branch doesn't track origin/main; the first push sets its upstream.

.EXAMPLE
    ./New-Branch.cmd feat on-watch-settings
    ./New-Branch.cmd fix reset-race -Worktree
#>
param(
    [Parameter(Mandatory = $true)] [string]$Type,
    [Parameter(Mandatory = $true)] [string]$Slug,
    [switch]$Worktree
)

$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root
$branch = "$Type/$Slug"

py tools/ci/conventions.py branch $branch
if ($LASTEXITCODE -ne 0) {
    exit 1
}
git fetch --quiet origin main
if ($LASTEXITCODE -ne 0) {
    exit 1
}

if ($Worktree) {
    $dir = ".claude/worktrees/$Type-$Slug"
    git worktree add --no-track -b $branch $dir origin/main
    if ($LASTEXITCODE -ne 0) {
        exit 1
    }
    Write-Host "Worktree ready: cd $dir" -ForegroundColor Green
} else {
    git switch --no-track -c $branch origin/main
    if ($LASTEXITCODE -ne 0) {
        exit 1
    }
}
Write-Host "When it's ready: git push -u origin HEAD, then gh pr create --fill (CONTRIBUTING.md)."
