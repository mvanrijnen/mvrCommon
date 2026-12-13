@echo off
REM Builds MyApp and its tests (Win64) with MSBuild, runs the tests, and fails on any compiler warning or hint.
REM   build.cmd            Debug
REM   build.cmd Release    Release
REM
REM Toolchain from the central {CONFIG_ROOT}\build_d13.ini (CONFIG_ROOT default D:\Data, override with
REM DELPHI_BUILD_CONFIG_PATH): DELPHI_ROOT gives rsvars.bat. The version number comes from mvrCommon's
REM tools\Version.targets (imported by MyApp.dproj); the DCU folder from tools\DcuOutput.props.
REM Logs: Win64\buildlogs.

setlocal EnableExtensions
set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "CONFIG=Debug"
if not "%~1"=="" set "CONFIG=%~1"

set "CONFIG_ROOT=D:\Data"
if defined DELPHI_BUILD_CONFIG_PATH set "CONFIG_ROOT=%DELPHI_BUILD_CONFIG_PATH%"
set "BUILD_INI=%CONFIG_ROOT%\build_d13.ini"
if not exist "%BUILD_INI%" goto :no_ini
for /f "tokens=1,* delims==" %%a in ('findstr /B /C:"DELPHI_ROOT=" "%BUILD_INI%"') do set "DELPHI_ROOT=%%b"
REM No echo of the path inside a ( ) block: "Program Files (x86)" would end the block.
if not exist "%DELPHI_ROOT%\bin\rsvars.bat" goto :no_rsvars
if not exist "%ROOT%\3thParty\mvrCommon\tools\Version.targets" goto :no_common
call "%DELPHI_ROOT%\bin\rsvars.bat"

set "LOGDIR=%ROOT%\Win64\buildlogs"
if not exist "%LOGDIR%" mkdir "%LOGDIR%"

call :build "%ROOT%\MyApp.dproj" MyApp || goto :failed
call :build "%ROOT%\Tests\MyAppTests.dproj" MyAppTests || goto :failed

echo === Run tests ===
"%ROOT%\Tests\Win64\%CONFIG%\MyAppTests.exe" --exitbehavior:Continue
if errorlevel 1 goto :failed

echo.
echo === MyApp %CONFIG% OK ===
exit /b 0

:build
echo === Build %~2 (%CONFIG%, Win64) ===
msbuild "%~1" /t:Build /p:Config=%CONFIG% /p:Platform=Win64 /nologo /v:normal >"%LOGDIR%\%~2.txt" 2>&1
set "RC=%ERRORLEVEL%"
REM Compiler warnings and hints have a code such as W1036 or H2164; a clean build has none.
findstr /R /C:" [EFWH][0-9][0-9][0-9][0-9]: " "%LOGDIR%\%~2.txt" && set "RC=1"
if not "%RC%"=="0" echo FAILED: %~2, see %LOGDIR%\%~2.txt
exit /b %RC%

:no_ini
echo ERROR: %BUILD_INI% does not exist.
exit /b 65

:no_rsvars
echo ERROR: no rsvars.bat under DELPHI_ROOT in %BUILD_INI%.
exit /b 66

:no_common
echo ERROR: 3thParty\mvrCommon is missing. Run: git submodule update --init
exit /b 67

:failed
echo.
echo === MyApp FAILED ===
exit /b 1
