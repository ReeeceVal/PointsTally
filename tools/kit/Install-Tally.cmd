@echo off
rem Installs Tally on a Garmin watch plugged in over USB. Unzip the kit first, then double-click
rem this. It starts kit\install.ps1, which shows one small window (ROADMAP #042).
rem   Install-Tally.cmd -Show 4    draw problem 4's screen without a watch (1-11, ready, installing, done)
setlocal
cd /d "%~dp0"
if not exist "kit\install.ps1" goto notunzipped
rem PowerShell's own error text goes to the report, never to this console.
set "ERRORS=%TEMP%\Tally-install-errors.txt"
powershell -NoProfile -ExecutionPolicy Bypass -File "kit\install.ps1" -HideConsole %* 2>"%ERRORS%"
if %errorlevel%==11 goto locked
if errorlevel 1 goto blocked
exit /b 0

rem Problem 1: opened from inside the zip, so the rest of the kit isn't beside this file.
:notunzipped
powershell -NoProfile -Command "Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show('The files weren''t unzipped first.' + [char]13 + [char]10 + [char]13 + [char]10 + '1.  Right-click the zip file and choose Extract All.' + [char]13 + [char]10 + '2.  Open the new folder, and double-click Install-Tally there.' + [char]13 + [char]10 + [char]13 + [char]10 + 'Problem 1', 'Install Tally')" 2>nul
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
call :report 9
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

rem Problem 11: PowerShell runs locked (Constrained Language Mode), set by a school's or
rem employer's policy or by Smart App Control. Nothing can reach the watch from it, so this
rem opens the how-to and the kit's watches folder for the copy by hand.
:locked
call :report 11
echo.
echo   This PC is locked by whoever looks after it.
echo.
echo   1.  Copy the app by hand: in How to install, which I've opened, follow "Without the installer". I've opened the folder with the app too.
echo   2.  Or try a home PC, if you have one.
echo   3.  To see if this is a school or work PC: Settings, Accounts, Access work or school.
echo.
echo   Problem 11
echo.
echo   Still stuck? Send me a photo of this window.
echo.
start "" explorer "%~dp0watches"
start "" "%~dp0How to install.html"
pause
exit /b 11

rem The report on the Desktop for the problems shown here: the number, the kit and Windows
rem versions, PowerShell's language mode, and its error text with the user name masked.
rem The values are read with !...! inside the block: a %...% value is pasted in before the block
rem is parsed, so the ) of "(none)" would end it early and send the rest to the console.
:report
if not exist "%USERPROFILE%\Desktop" exit /b 0
setlocal EnableDelayedExpansion
set "VERSION=(none)"
if exist "kit\version.txt" set /p VERSION=<"kit\version.txt"
set "MODE=(none)"
for /f "usebackq delims=" %%m in (`powershell -NoProfile -Command "$ExecutionContext.SessionState.LanguageMode" 2^>nul`) do set "MODE=%%m"
> "%USERPROFILE%\Desktop\Tally install report.txt" (
    echo Tally install report
    echo.
    echo Problem: %1
    echo Step: start
    echo Kit version: !VERSION!
    ver
    echo Language mode: !MODE!
    echo Error:
    if exist "%ERRORS%" call :masked "%ERRORS%"
)
endlocal
exit /b 0

rem Prints the file %1 with the user name replaced by %USERNAME%, as the window's report does.
:masked
setlocal EnableDelayedExpansion
for /f "usebackq delims=" %%l in (%1) do (
    set "line=%%l"
    if defined USERNAME set "line=!line:%USERNAME%=%%USERNAME%%!"
    echo(!line!
)
endlocal
exit /b 0
