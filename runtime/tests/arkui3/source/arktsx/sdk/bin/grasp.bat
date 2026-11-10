@echo off
@rem Invokes the grasp CLI (MCP client for the koala-grasp server). Path
@rem resolved relative to this script's location - no environment variable
@rem required.
@rem
@rem Two layouts are supported:
@rem   - dist:   <SDK_ROOT>\bin\  -> ..\node_modules\@arktsx\grasp\...
@rem   - source: arktsx\sdk\bin\  -> ..\..\..\node_modules\@arktsx\grasp\...

setlocal enableextensions

set "DIR=%~dp0"
if "%DIR:~-1%"=="\" set "DIR=%DIR:~0,-1%"

set "GRASP_JS="
if exist "%DIR%\..\node_modules\@arktsx\grasp\dist\bin\grasp.js" set "GRASP_JS=%DIR%\..\node_modules\@arktsx\grasp\dist\bin\grasp.js"
if not defined GRASP_JS if exist "%DIR%\..\..\..\node_modules\@arktsx\grasp\dist\bin\grasp.js" set "GRASP_JS=%DIR%\..\..\..\node_modules\@arktsx\grasp\dist\bin\grasp.js"

if not defined GRASP_JS (
    echo error: grasp.js not found near %DIR% >&2
    exit /b 2
)

node "%GRASP_JS%" %*
exit /b %ERRORLEVEL%
