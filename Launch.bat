@echo off
title Spotify Control Center
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0src\App.ps1"
