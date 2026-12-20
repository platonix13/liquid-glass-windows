@echo off
rem Installs Liquid Glass for Windows 11 (asks for admin rights).
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install.ps1" %*
