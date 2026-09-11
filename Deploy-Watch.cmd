@echo off
rem Puts the field on the watch over USB: builds bin\PointTally.prg, copies it to GARMIN\Apps
rem (moving a not-yet-installed copy off first) and checks the copy. Unplug to install.
rem   Deploy-Watch.cmd            build, then copy
rem   Deploy-Watch.cmd -NoBuild   copy what's already in bin\
rem From Claude Code's shell mode:  ! ./Deploy-Watch.cmd
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\deploy_watch.ps1" %*
if errorlevel 1 pause
