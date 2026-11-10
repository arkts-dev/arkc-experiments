@echo off
@rem Invokes the arkui3 SDK CLI. Path resolved relative to this script's
@rem location - no environment variable required.
@rem
@rem Two layouts are supported:
@rem   - dist:   <SDK_ROOT>\bin\  -> ..\arktsx\sdk\cli
@rem   - source: arktsx\sdk\bin\  -> ..\cli

setlocal enableextensions

set "DIR=%~dp0"
if "%DIR:~-1%"=="\" set "DIR=%DIR:~0,-1%"

set "ARKUI3_DIR="
if exist "%DIR%\..\arktsx\sdk\cli" set "ARKUI3_DIR=%DIR%\..\arktsx\sdk\cli"
if not defined ARKUI3_DIR if exist "%DIR%\..\cli" set "ARKUI3_DIR=%DIR%\..\cli"

if not defined ARKUI3_DIR (
    echo error: arkui3 CLI not found near %DIR% >&2
    exit /b 2
)

node "%ARKUI3_DIR%" %*
exit /b %ERRORLEVEL%
