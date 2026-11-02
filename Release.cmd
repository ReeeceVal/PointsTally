@echo off
rem Releases the next version of the apps (ROADMAP #046): opens its PR. You merge it, then tag it.
rem   Release.cmd -Beta              the next beta, 1.0.0-b1 -> 1.0.0-b2
rem   Release.cmd -Tag               after merging: tag the release v<version> and push the tag
rem   Release.cmd -Beta -Minor       from a plain 1.0.0: 1.1.0-b1
rem   Release.cmd -Final             the store release of the current beta, 1.0.0-b3 -> 1.0.0
rem   Release.cmd -Beta -Here        commit the next beta on this branch, for its own PR to carry
rem   add -DryRun to stop after the commit
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\release.ps1" %*
if errorlevel 1 pause
