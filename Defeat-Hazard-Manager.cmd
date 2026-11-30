@echo off
rem Defeat-Hazard Manager: compilar, precargar shaders, configurar, elegir el juego y jugar desde una ventana.
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0scripts\manager.ps1"
