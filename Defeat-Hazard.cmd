@echo off
rem Defeat-Hazard: compila lo que haya cambiado y arranca el juego.
rem Opciones: ver scripts\play-defeat.ps1 (por ejemplo: Defeat-Hazard.cmd -SeriesS  o  -Dlss off).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\play-defeat.ps1" %*
if errorlevel 1 pause
