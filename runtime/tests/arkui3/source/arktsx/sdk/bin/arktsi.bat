@echo off
@rem Invokes the ArkTSi CLI. Path resolved relative to this script's location
@rem - no environment variable required.
@rem
@rem Two layouts are supported:
@rem   - dist:   <SDK_ROOT>\bin\  -> ..\node_modules\@idlizer\ui2abc\...
@rem   - source: arktsx\sdk\bin\  -> ..\..\node_modules\@idlizer\ui2abc\...

setlocal enableextensions

set "DIR=%~dp0"
if "%DIR:~-1%"=="\" set "DIR=%DIR:~0,-1%"

set "ARKTSI_CJS="
if exist "%DIR%\..\node_modules\@idlizer\ui2abc\dest\node_modules\@koalaui\arktsi\dist\arktsi.cjs" set "ARKTSI_CJS=%DIR%\..\node_modules\@idlizer\ui2abc\dest\node_modules\@koalaui\arktsi\dist\arktsi.cjs"
if not defined ARKTSI_CJS if exist "%DIR%\..\..\..\node_modules\@idlizer\ui2abc\dest\node_modules\@koalaui\arktsi\dist\arktsi.cjs" set "ARKTSI_CJS=%DIR%\..\..\..\node_modules\@idlizer\ui2abc\dest\node_modules\@koalaui\arktsi\dist\arktsi.cjs"

if not defined ARKTSI_CJS (
    echo error: arktsi.cjs not found near %DIR% >&2
    exit /b 2
)

node "%ARKTSI_CJS%" %*
exit /b %ERRORLEVEL%
