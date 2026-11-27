@echo off
setlocal
chcp 65001 >nul 2>&1
title Defeat-Hazard - Build, Prewarm DXIL Wave32 & Run (NVIDIA RTX 3080 10GB)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\play-rtx3080.ps1" %*
if errorlevel 1 (
    echo.
    echo [ERROR] El proceso termino con codigo de salida %ERRORLEVEL%.
    pause
)
