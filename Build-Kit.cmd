@echo off
rem Builds the friends' kit zip into dist\ (ROADMAP #042): the glance app for every kit watch,
rem the installer and the how-to. Only from a clean main; -Draft builds anyway, to try it out.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\kit\build_kit.ps1" %*
if errorlevel 1 pause
