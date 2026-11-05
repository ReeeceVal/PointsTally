@echo off
rem Runs the simulator checks (builds, unit tests, screens) in GitHub's CI for this branch's HEAD.
rem   CI-Test.cmd              push, then find or start the CI run for HEAD, wait, and summarise it
rem   CI-Test.cmd --no-push    the same for a HEAD that's already pushed
rem   CI-Test.cmd --new        start a fresh manual run, even if HEAD has one
rem   CI-Test.cmd --run <id>   only summarise a given run
rem From Claude Code's shell mode:  ! ./CI-Test.cmd
cd /d "%~dp0"
py tools\ci\ci_test.py %*
if errorlevel 1 pause
