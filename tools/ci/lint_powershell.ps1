<#
.SYNOPSIS
    Lints every tracked PowerShell script and module: parse errors first, then PSScriptAnalyzer.

.DESCRIPTION
    CI runs it with -InstallAnalyzer, which installs the pinned PSScriptAnalyzer if it's missing.
    Locally it uses PSScriptAnalyzer when installed, and otherwise only checks that the scripts
    parse. PSScriptAnalyzerSettings.psd1 next to this file sets the rules.
#>
param([switch]$InstallAnalyzer)

$AnalyzerVersion = '1.25.0'
$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Settings = Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1'
# Tracked scripts plus new ones that aren't gitignored, so a local run covers uncommitted work.
$scripts = @(git -C $Root ls-files --cached --others --exclude-standard '*.ps1' '*.psm1' | ForEach-Object { Join-Path $Root $_ })
$problems = 0

foreach ($script in $scripts) {
    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($script, [ref]$tokens, [ref]$errors)
    foreach ($e in $errors) {
        Write-Host "${script}:$($e.Extent.StartLineNumber): $($e.Message)" -ForegroundColor Red
        $problems++
    }
}
Write-Host "Parsed $($scripts.Count) scripts."

$installed = Get-Module -ListAvailable PSScriptAnalyzer | Where-Object { $_.Version -eq $AnalyzerVersion }
if (-not $installed -and $InstallAnalyzer) {
    Install-Module PSScriptAnalyzer -RequiredVersion $AnalyzerVersion -Scope CurrentUser -Force
    $installed = $true
}
if ($installed) {
    Import-Module PSScriptAnalyzer -RequiredVersion $AnalyzerVersion
    $results = @($scripts | ForEach-Object { Invoke-ScriptAnalyzer -Path $_ -Settings $Settings })
    foreach ($r in $results) {
        Write-Host "$($r.ScriptName):$($r.Line): [$($r.Severity) $($r.RuleName)] $($r.Message)" -ForegroundColor Red
    }
    $problems += $results.Count
    Write-Host "PSScriptAnalyzer $AnalyzerVersion`: $($results.Count) finding(s)."
} else {
    Write-Host "PSScriptAnalyzer $AnalyzerVersion isn't installed, so only parse errors were checked (CI runs the full lint)." -ForegroundColor Yellow
}

if ($problems) {
    exit 1
}
