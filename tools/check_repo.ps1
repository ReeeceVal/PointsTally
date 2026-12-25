<#
.SYNOPSIS
    Runs the CI checks locally, so a green run here should mean a green PR.

.DESCRIPTION
    Branch name, commit messages since origin/main, repo hygiene and rules table, Python tests
    and lint, PowerShell lint and the friends' kit tests, and a compile of the Monkey C the branch touches (committed or
    not, no simulator). -MonkeyC runs both apps' builds and unit tests in the simulator instead
    (Sim.cmd test), which CI runs in a container.
    -InstallHooks turns on the Git hooks in .githooks for this clone; every worktree shares them.

.EXAMPLE
    ./Check-Repo.cmd
    ./Check-Repo.cmd -MonkeyC
    ./Check-Repo.cmd -InstallHooks
#>
param(
    [switch]$MonkeyC,
    [switch]$InstallHooks
)

$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root
$failed = New-Object System.Collections.Generic.List[string]

#! Runs one check and records it as failed if it ends with a non-zero exit code.
function Invoke-Check([string]$Name, [scriptblock]$Check) {
    Write-Host "== $Name" -ForegroundColor Cyan
    $global:LASTEXITCODE = 0
    & $Check
    if ($LASTEXITCODE -ne 0) {
        $failed.Add($Name)
    }
}

if ($InstallHooks) {
    git config core.hooksPath .githooks
    Write-Host 'Git hooks on: commit-msg and pre-push from .githooks.' -ForegroundColor Green
} elseif ((git config --get core.hooksPath) -ne '.githooks') {
    Write-Host 'The Git hooks are off. Turn them on with: ./Check-Repo.cmd -InstallHooks' -ForegroundColor Yellow
}

$branch = git rev-parse --abbrev-ref HEAD
if ($branch -ne 'main') {
    # Claude Code worktree branches (worktree-feat-x) are pushed as feat/x.
    $remoteBranch = py tools/ci/conventions.py remote-branch $branch
    Invoke-Check "Branch name ($remoteBranch)" { py tools/ci/conventions.py branch $remoteBranch }
}
Invoke-Check 'Commit messages since origin/main' { py tools/ci/conventions.py commits origin/main..HEAD }
Invoke-Check 'Repo checks' { py tools/ci/repo_checks.py }
Invoke-Check 'Python tests: missed-workout check' { py tools/test_check_sessions.py }
Invoke-Check 'Python tests: quality report' { py tools/test_quality_report.py }
Invoke-Check 'Python tests: Personal API' { py tools/test_personal_api.py }
Invoke-Check 'Python tests: alert report' { py tools/test_alert_report.py }
Invoke-Check 'Python tests: spec viewer' { py tools/test_spec.py }
Invoke-Check 'Python tests: settings preview' { py tools/test_settings_preview.py }
Invoke-Check 'Python tests: version' { py tools/test_version.py }
Invoke-Check 'Python tests: roadmap board' { py tools/test_roadmap.py }
Invoke-Check 'Python tests: CI checks' { py tools/ci/test_ci.py }

py -m ruff --version *> $null
if ($LASTEXITCODE -eq 0) {
    Invoke-Check 'Python lint' { py -m ruff check tools }
} else {
    Write-Host '== Python lint skipped: ruff not installed (py -m pip install ruff). CI runs it.' -ForegroundColor Yellow
}
Invoke-Check 'PowerShell lint' { & "$PSScriptRoot\ci\lint_powershell.ps1" }
Invoke-Check "PowerShell tests: friends' kit" { powershell -NoProfile -File "$PSScriptRoot\kit\test_kit.ps1" }
if ($MonkeyC) {
    Invoke-Check 'Monkey C build and unit tests: field' { & "$PSScriptRoot\sim.ps1" test -Project field }
    Invoke-Check 'Monkey C build and unit tests: glance' { & "$PSScriptRoot\sim.ps1" test -Project glance }
    Invoke-Check 'Monkey C build and unit tests: widget' { & "$PSScriptRoot\sim.ps1" test -Project widget }
    Invoke-Check 'Monkey C build and unit tests: api' { & "$PSScriptRoot\sim.ps1" test -Project api }
} else {
    # The pre-push hook runs the same compile for the commits it pushes (ROADMAP #045).
    Invoke-Check 'Monkey C compile (no simulator)' { py tools/ci/compile_check.py local }
}

Write-Host ''
if ($failed.Count) {
    Write-Host "FAILED: $($failed -join ', ')" -ForegroundColor Red
    exit 1
}
Write-Host 'All checks passed.' -ForegroundColor Green
