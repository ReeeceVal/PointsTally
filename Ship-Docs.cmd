@echo off
rem Ships a docs-only change: branch from origin/main, commit, push, open the PR. You merge it.
rem   Ship-Docs.cmd roadmap-step-points "add the step-points idea to the roadmap"
rem   Ship-Docs.cmd spec-033 "write the spec for the cut-down field" -Scope field
rem   add -DryRun to stop after the commit, -KeepLocal to keep the shipped files here
rem From Claude Code's shell mode:  ! ./Ship-Docs.cmd <slug> "<subject>"
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\ship_docs.ps1" %*
if errorlevel 1 pause
