@echo off
setlocal

set "APP=%~dp0DropImageFolderApp.ps1"

if not exist "%APP%" (
    echo App file not found:
    echo %APP%
    echo.
    pause
    exit /b 1
)

powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%APP%"

if errorlevel 1 (
    echo.
    echo App closed with an error.
    echo.
    pause
)

