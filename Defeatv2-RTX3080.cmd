@echo off
rem Defeatv2-Hazard para GeForce RTX 3080 (10 GB): compila lo que haya cambiado y arranca el juego.
rem Opciones: ver scripts\play-defeatv2.ps1 (por ejemplo: Defeatv2-RTX3080.cmd -SeriesS  o  -Dlss off).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\play-defeatv2.ps1" %*
if errorlevel 1 pause
