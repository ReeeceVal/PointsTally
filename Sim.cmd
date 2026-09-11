@echo off
rem Opens the Connect IQ simulator with PointTally loaded (double-click, or run with arguments).
rem   Sim.cmd open          build, restart the simulator and load the field
rem   Sim.cmd open -Demo    the same, with a fake live session (-DemoHr 140 -DemoMinutes 20)
rem   Sim.cmd close         close the simulator
rem   Sim.cmd test          build and run the unit tests
rem From Claude Code's shell mode:  ! ./Sim.cmd open -Demo
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\sim.ps1" %*
if errorlevel 1 pause
