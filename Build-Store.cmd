@echo off
rem Builds the store upload file into dist\store\ (build-store): Tally.iq from the release tag,
rem with the store's app ID. -Beta builds Tally-beta.iq with the beta's own ID. -Tag v1.0.0 picks the tag.
cd /d "%~dp0"
py tools\store\build_store.py %*
if errorlevel 1 pause
