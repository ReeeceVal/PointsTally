@echo off
rem Double-click me. Copies PointTally's log and recent activities off the watch (over USB),
rem then checks that every watch activity has a matching SESSION line, and runs the glance app's
rem quality report (ROADMAP #032).
cd /d "%~dp0"
title PointTally missed-workout check
echo Copying from the watch...
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\pull_watch.ps1"
if errorlevel 1 (
    echo.
    echo Couldn't copy from the watch, so checking what was copied last time.
)
echo.
py tools\check_sessions.py %*
echo.
py tools\quality_report.py
echo.
echo These reports are also saved in watch_data\report.txt and watch_data\quality_report.txt
pause
