@echo off
rem Installs Tally on a Garmin watch plugged in over USB. Unzip the kit first, then double-click
rem this. It starts kit\install.ps1, which shows one small window (ROADMAP #042).
rem   Install-Tally.cmd -Show 4    draw problem 4's screen without a watch (1-10, ready, installing, done)
cd /d "%~dp0"
if not exist "kit\install.ps1" goto notunzipped
powershell -NoProfile -ExecutionPolicy Bypass -File "kit\install.ps1" -HideConsole %*
if errorlevel 1 goto blocked
exit /b 0

rem Problem 1: opened from inside the zip, so the rest of the kit isn't beside this file.
:notunzipped
powershell -NoProfile -Command "Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show('The files weren''t unzipped first.' + [char]13 + [char]10 + [char]13 + [char]10 + '1.  Right-click the zip file and choose Extract All.' + [char]13 + [char]10 + '2.  Open the new folder, and double-click Install-Tally there.' + [char]13 + [char]10 + [char]13 + [char]10 + 'Problem 1', 'Install Tally')"
if not errorlevel 1 exit /b 1
echo.
echo   The files weren't unzipped first.
echo.
echo   1.  Right-click the zip file and choose Extract All.
echo   2.  Open the new folder, and double-click Install-Tally there.
echo.
echo   Problem 1
echo.
pause
exit /b 1

rem Problem 9: PowerShell didn't start or wasn't allowed to run the installer.
:blocked
if exist "%USERPROFILE%\Desktop" (
    > "%USERPROFILE%\Desktop\Tally install report.txt" (
        echo Tally install report
        echo.
        echo Problem: 9
        echo Step: start
        ver
    )
)
echo.
echo   Windows won't let this run on this PC.
echo.
echo   1.  Try a home PC: work laptops often block this.
echo   2.  Or copy the app by hand: see "Without the installer" in How to install.
echo.
echo   Problem 9
echo.
echo   Still stuck? Send me a photo of this window.
echo.
pause
exit /b 9
