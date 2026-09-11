@echo off
rem Runs the CI checks locally (double-click, or run with arguments).
rem   Check-Repo.cmd                 conventions, repo checks, Python tests and lint, PowerShell lint
rem   Check-Repo.cmd -MonkeyC        also build and run the unit tests in the simulator
rem   Check-Repo.cmd -InstallHooks   turn on the Git hooks in .githooks (once per clone)
rem From Claude Code's shell mode:  ! ./Check-Repo.cmd
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\check_repo.ps1" %*
if errorlevel 1 pause
