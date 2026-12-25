@echo off
rem Builds the API beta's upload file: dist\store\weekly\WeeklyPoints.iq, for its own private store listing.
rem With --widget, the build for older watches: dist\store\weekly-widget\WeeklyWidget.iq (weekly-widget).
rem It builds the commit checked out here, merged or not, and never the daily beta or release.
cd /d "%~dp0"
py tools\store\build_api_beta.py %*
if errorlevel 1 pause
