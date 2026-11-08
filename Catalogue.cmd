@echo off
rem Builds the screen catalogue: every glance-app screen on every watch, in one page, with what
rem each should show. The screenshots are captured in GitHub's CI, only when this asks.
rem   Catalogue.cmd              push, capture this branch's HEAD (or reuse a capture of it), open the page
rem   Catalogue.cmd --new        capture again, even if HEAD has a capture
rem   Catalogue.cmd --run <id>   the page from a given CI run
rem   Catalogue.cmd --from <dir> the page from a capture already on this PC
cd /d "%~dp0"
py tools\screens\catalogue.py %*
if errorlevel 1 pause
