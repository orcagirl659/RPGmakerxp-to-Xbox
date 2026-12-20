@echo off
rem Drag a game folder onto this file to install it on the Xbox (or double-click to choose a folder).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-game.ps1" %*
