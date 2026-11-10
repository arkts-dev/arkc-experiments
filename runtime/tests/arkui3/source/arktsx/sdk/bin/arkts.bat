@echo off
@rem Invokes the ArkTS CLI (smart-arkts frontend). Path resolved relative
@rem to this script's location - no environment variable required.
@rem
@rem Two layouts are supported:
@rem   - dist:   <SDK_ROOT>\bin\  -> ..\node_modules\@idlizer\ui2abc\...
@rem   - source: arktsx\sdk\bin\  -> ..\..\node_modules\@idlizer\ui2abc\...

setlocal enableextensions

set "DIR=%~dp0"
if "%DIR:~-1%"=="\" set "DIR=%DIR:~0,-1%"

set "ARKTS_CJS="
if exist "%DIR%\..\node_modules\@idlizer\ui2abc\dest\node_modules\@koalaui\arkts\dist\arkts.cjs" set "ARKTS_CJS=%DIR%\..\node_modules\@idlizer\ui2abc\dest\node_modules\@koalaui\arkts\dist\arkts.cjs"
if not defined ARKTS_CJS if exist "%DIR%\..\..\..\node_modules\@idlizer\ui2abc\dest\node_modules\@koalaui\arkts\dist\arkts.cjs" set "ARKTS_CJS=%DIR%\..\..\..\node_modules\@idlizer\ui2abc\dest\node_modules\@koalaui\arkts\dist\arkts.cjs"

if not defined ARKTS_CJS (
    echo error: arkts.cjs not found near %DIR% >&2
    exit /b 2
)

node "%ARKTS_CJS%" %*
exit /b %ERRORLEVEL%
