@echo off
rem Removes Liquid Glass. Add -RemoveMods to delete the mods too.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\uninstall.ps1" %*
