@echo off
rem Fills the store text's placeholders (app-rename): one .txt per box of tools\store\listing.md,
rem and the privacy note, in dist\store\text\, from the values in %USERPROFILE%\.garmin\store-vars.env
rem (one KEY=value per line, outside the repo). --vars points at another file.
cd /d "%~dp0"
py tools\store\fill_listing.py %*
if errorlevel 1 pause
