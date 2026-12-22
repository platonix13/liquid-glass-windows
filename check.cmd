@echo off
rem Checks the installation and writes a report to the desktop (asks for admin rights).
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\check.ps1" %*
