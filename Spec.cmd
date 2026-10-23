@echo off
rem Double-click me. Shows a feature spec as a read-only page in your browser (ROADMAP #050):
rem this worktree's spec, or a list of the specs in progress to pick from.
rem   Spec.cmd 048       opens spec 048
rem   Spec.cmd --list    lists the specs in progress
cd /d "%~dp0"
py tools\spec.py %*
if errorlevel 1 pause
