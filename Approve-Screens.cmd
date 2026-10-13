@echo off
rem Approves the glance app's screens from this branch's latest CI run (double-click, or run with arguments).
rem   Approve-Screens.cmd               download, list the changes, open the contact sheet, ask, commit
rem   Approve-Screens.cmd -Yes -NoOpen  the same without asking or opening (agents, after a look)
rem   Approve-Screens.cmd -Run <id>     take a given CI run rather than the one for HEAD
rem From Claude Code's shell mode:  ! ./Approve-Screens.cmd
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\approve_screens.ps1" %*
if errorlevel 1 pause
