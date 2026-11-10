@echo off
@rem Proxy for the `arkts.android.app` Gradle plugin.
@rem
@rem Invoked by ArktsAndroidAppPlugin.runBundleScript with exactly two
@rem positional arguments:
@rem   %1 = ArkTS project root (cwd for `arkts build`)
@rem   %2 = output directory
@rem
@rem Resolves `dist\arkui3.js` relative to this script's location and
@rem dispatches to `arkui3 tool bundle-resource --platform android`. Two candidate
@rem paths cover both layouts:
@rem   - source: arktsx\sdk\bin\  -> ..\cli\dist\arkui3.js
@rem   - dist:   <SDK_ROOT>\bin\  -> ..\arktsx\sdk\cli\dist\arkui3.js
@rem
@rem Gradle runs this script from the Android build's CWD, where `arkui3`
@rem is not on PATH, so we resolve the JS directly and invoke `node`.

setlocal enableextensions

if "%~2"=="" goto :usage
if not "%~3"=="" goto :usage

set "DIR=%~dp0"
if "%DIR:~-1%"=="\" set "DIR=%DIR:~0,-1%"

set "ARKUI3_JS="
if exist "%DIR%\..\cli\dist\arkui3.js" set "ARKUI3_JS=%DIR%\..\cli\dist\arkui3.js"
if not defined ARKUI3_JS if exist "%DIR%\..\arktsx\sdk\cli\dist\arkui3.js" set "ARKUI3_JS=%DIR%\..\arktsx\sdk\cli\dist\arkui3.js"

if not defined ARKUI3_JS (
    echo error: arkui3.js not found near %DIR% >&2
    echo        tried ..\cli\dist\arkui3.js and ..\arktsx\sdk\cli\dist\arkui3.js >&2
    echo        run 'npm run compile' in @arktsx/sdk to build the CLI. >&2
    exit /b 2
)

node "%ARKUI3_JS%" tool bundle-resource --platform android "%~1" "%~2"
exit /b %ERRORLEVEL%

:usage
echo usage: android-bundle-resources ^<project_dir^> ^<out_dir^> >&2
exit /b 2
