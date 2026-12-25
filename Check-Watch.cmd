@echo off
rem Double-click me. Copies PointTally's log and recent activities off the watch (over USB),
rem then checks that every watch activity has a matching SESSION line, and runs the glance app's
rem quality report (ROADMAP #032). A watch with PointTally Widget (#052) gets only the quality
rem report, from watch_data\widget, since it has no data field.
cd /d "%~dp0"
title PointTally missed-workout check
echo Copying from the watch...
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\pull_watch.ps1"
rem errorlevel N means N or more, so the highest code comes first.
if errorlevel 4 (
    echo.
    echo Couldn't copy from the watch with PointTally Widget, so checking what was copied from it last time.
    goto widget
)
if errorlevel 3 goto widget
if errorlevel 2 (
    echo.
    echo No watch to copy from, so checking what was copied from the Vivoactive 5 last time.
) else if errorlevel 1 (
    echo.
    echo Couldn't copy from the watch, so checking what was copied last time.
)
echo.
py tools\check_sessions.py %*
echo.
rem With a Personal API key saved (ROADMAP personal-api), the quality report sets Garmin's own
rem average heart rate beside each FIT file's. Without one this does nothing.
py tools\personal_api.py fetch --if-key
py tools\quality_report.py
echo.
rem Weekly Points: its alerts, and its estimates beside Garmin's figures (weekly-alerts).
py tools\alert_report.py
echo.
echo These reports are also saved in watch_data: report.txt, quality_report.txt and alert_report.txt
pause
exit /b

:widget
echo.
py tools\quality_report.py --data watch_data\widget --app widget
echo.
echo This report is also saved in watch_data\widget\quality_report.txt
pause
