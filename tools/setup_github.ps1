<#
.SYNOPSIS
    Applies the GitHub settings the workflow relies on: squash-only merges, branch clean-up,
    a read-only Actions token, and the ruleset that protects main.

.DESCRIPTION
    Run it once, and again after editing .github/rulesets/main.json. Needs gh logged in as a
    repo admin. Safe to re-run: the ruleset is updated in place.

    GitHub only enforces rulesets on public repos, or private ones on a paid plan. On a free
    private repo that step fails with a warning, and the pre-push hook is the only guard on main
    until the repo goes public. Run this again straight after making it public.
#>

$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root
$repo = gh repo view --json nameWithOwner --jq .nameWithOwner
if ($LASTEXITCODE -ne 0 -or -not $repo) {
    Write-Host 'gh could not find the repo. Run gh auth login first.' -ForegroundColor Red
    exit 1
}
$failed = 0

#! Runs gh api and reports the outcome. Returns the output on success.
function Invoke-Gh([string]$What, [string[]]$GhArgs, [switch]$Optional) {
    $output = gh api @GhArgs 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "ok   $What" -ForegroundColor Green
        return $output
    }
    $colour = if ($Optional) { 'Yellow' } else { 'Red' }
    Write-Host "FAIL $What`n     $output" -ForegroundColor $colour
    if (-not $Optional) {
        $script:failed++
    }
}

Write-Host "Configuring $repo"

# Squash merge only: the PR title becomes the commit on main, and the branch's commit
# messages become its body.
Invoke-Gh 'Merge settings: squash only, PR title as the commit' @('-X', 'PATCH', "repos/$repo",
    '-F', 'allow_squash_merge=true', '-F', 'allow_merge_commit=false', '-F', 'allow_rebase_merge=false',
    '-f', 'squash_merge_commit_title=PR_TITLE', '-f', 'squash_merge_commit_message=COMMIT_MESSAGES',
    '-F', 'delete_branch_on_merge=true', '-F', 'allow_update_branch=true') | Out-Null

# Auto-merge ("merge when CI passes") is only offered on public repos and paid plans.
Invoke-Gh 'Auto-merge' @('-X', 'PATCH', "repos/$repo", '-F', 'allow_auto_merge=true') -Optional | Out-Null

Invoke-Gh 'Actions token: read-only, cannot approve PRs' @('-X', 'PUT', "repos/$repo/actions/permissions/workflow",
    '-f', 'default_workflow_permissions=read', '-F', 'can_approve_pull_request_reviews=false') | Out-Null

$rulesetFile = '.github/rulesets/main.json'
$name = (Get-Content $rulesetFile -Raw | ConvertFrom-Json).name
$existing = gh api "repos/$repo/rulesets" --jq ".[] | select(.name == `"$name`") | .id" 2>$null
if ($existing) {
    Invoke-Gh "Ruleset '$name' (updated)" @('-X', 'PUT', "repos/$repo/rulesets/$existing", '--input', $rulesetFile) -Optional | Out-Null
} else {
    Invoke-Gh "Ruleset '$name' (created)" @('-X', 'POST', "repos/$repo/rulesets", '--input', $rulesetFile) -Optional | Out-Null
}
if ($LASTEXITCODE -ne 0) {
    Write-Host '     Rulesets need a public repo or a paid plan. Until then the pre-push hook guards main.' -ForegroundColor Yellow
}

if ($failed) {
    exit 1
}
