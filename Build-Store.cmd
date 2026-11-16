@echo off
rem Builds the store upload file (build-store): dist\store\release\Tally.iq from the release tag,
rem with the store's app ID. -Beta builds dist\store\beta\Tally.iq with the beta's own ID.
rem -Tag v1.0.0 picks the tag. Only a tag GitHub has, on a commit merged into main.
cd /d "%~dp0"
py tools\store\build_store.py %*
if errorlevel 1 pause
