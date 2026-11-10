@echo off
@rem Invokes the koala-grasp MCP server. Path resolved relative to this
@rem script's location - no environment variable required.
@rem
@rem Two layouts are supported:
@rem   - dist:   <SDK_ROOT>\bin\  -> ..\node_modules\koala-grasp\...
@rem   - source: arktsx\sdk\bin\  -> ..\..\..\node_modules\koala-grasp\...

setlocal enableextensions

set "DIR=%~dp0"
if "%DIR:~-1%"=="\" set "DIR=%DIR:~0,-1%"

set "GRASP_SERVER_JS="
if exist "%DIR%\..\node_modules\koala-grasp\dist\grasp-server.js" set "GRASP_SERVER_JS=%DIR%\..\node_modules\koala-grasp\dist\grasp-server.js"
if not defined GRASP_SERVER_JS if exist "%DIR%\..\..\..\node_modules\koala-grasp\dist\grasp-server.js" set "GRASP_SERVER_JS=%DIR%\..\..\..\node_modules\koala-grasp\dist\grasp-server.js"

if not defined GRASP_SERVER_JS (
    echo error: grasp-server.js not found near %DIR% >&2
    exit /b 2
)

node "%GRASP_SERVER_JS%" %*
exit /b %ERRORLEVEL%
