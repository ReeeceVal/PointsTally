@echo off
rem Starts a <type>/<slug> branch from the latest origin/main.
rem   New-Branch.cmd feat on-watch-settings            switch this checkout to feat/on-watch-settings
rem   New-Branch.cmd fix reset-race -Worktree          new worktree in .claude\worktrees\fix-reset-race
rem From Claude Code's shell mode:  ! ./New-Branch.cmd feat on-watch-settings -Worktree
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\new_branch.ps1" %*
if errorlevel 1 pause
