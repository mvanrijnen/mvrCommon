@echo off
REM Builds and checks mvrCommon. Run it before every push to main and before tools\promote-stable.ps1.
REM   build.cmd            all steps
REM   build.cmd nolinux    skip the Linux64 compile check
REM
REM 1. tests\mvrCommonTests.dpr for Win64 and Win32 (uses every unit; DUnitX ships with RAD Studio) and runs both.
REM 2. Every src\core unit for Linux64 (compile only, no link: the core must stay cross-platform for IPTVGateway).
REM
REM Toolchain from the central {CONFIG_ROOT}\build_d13.ini (CONFIG_ROOT default D:\Data, override with
REM DELPHI_BUILD_CONFIG_PATH), like the build.cmd of every project on this machine.
REM Output: .Output\<Platform>\Tests (exe) and %TEMP%\mvrCommon-dcu\<Platform> (dcu), both outside git.

setlocal EnableExtensions
set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"

set "CONFIG_ROOT=D:\Data"
if defined DELPHI_BUILD_CONFIG_PATH set "CONFIG_ROOT=%DELPHI_BUILD_CONFIG_PATH%"
set "BUILD_INI=%CONFIG_ROOT%\build_d13.ini"
if not exist "%BUILD_INI%" (
  echo ERROR: %BUILD_INI% does not exist.
  exit /b 65
)
for /f "tokens=1,* delims==" %%a in ('findstr /B /C:"DELPHI_ROOT=" "%BUILD_INI%"') do set "DELPHI_ROOT=%%b"
set "BDSBIN=%DELPHI_ROOT%\bin"
REM No echo of the path inside a ( ) block: "Program Files (x86)" would end the block.
if not exist "%BDSBIN%\dcc64.exe" goto :no_dcc

set "SRC=%ROOT%\src\core;%ROOT%\src\win;%ROOT%\src\ui"
set "DUNITX=%DELPHI_ROOT%\source\DunitX"
set "NS=Winapi;System.Win;Vcl;System;Data"
set "FAILED=0"

for %%P in (Win64 Win32) do call :build_tests %%P
if not "%FAILED%"=="0" goto :failed

if /I "%~1"=="nolinux" goto :done
set "LINUX_DCU=%TEMP%\mvrCommon-dcu\Linux64"
if not exist "%LINUX_DCU%" mkdir "%LINUX_DCU%"
echo === Linux64 compile check of src\core ===
for %%F in ("%ROOT%\src\core\*.pas") do (
  "%BDSBIN%\dcclinux64.exe" -Q -B "%%~fF" -U"%ROOT%\src\core" -N"%LINUX_DCU%" -NS"System" >"%LINUX_DCU%\%%~nF.txt" 2>&1
  if errorlevel 1 set "FAILED=1"
  findstr /C:" Warning: " /C:" Hint: " "%LINUX_DCU%\%%~nF.txt" >nul && set "FAILED=1"
)
REM Every message (errors, warnings, hints) of the Linux64 run; a clean build prints nothing here.
for %%F in ("%ROOT%\src\core\*.pas") do (
  findstr /C:" Error: " /C:" Fatal: " /C:" Warning: " /C:" Hint: " "%LINUX_DCU%\%%~nF.txt"
)
if not "%FAILED%"=="0" goto :failed

:done
echo.
echo === mvrCommon OK ===
exit /b 0

:no_dcc
echo ERROR: no dcc64.exe in %BDSBIN%.
exit /b 66

:failed
echo.
echo === mvrCommon FAILED ===
exit /b 1

:build_tests
set "PLATFORM=%~1"
set "DCC=dcc64.exe"
if /I "%PLATFORM%"=="Win32" set "DCC=dcc32.exe"
set "DCU_OUT=%TEMP%\mvrCommon-dcu\%PLATFORM%"
set "EXE_OUT=%ROOT%\.Output\%PLATFORM%\Tests"
if not exist "%DCU_OUT%" mkdir "%DCU_OUT%"
if not exist "%EXE_OUT%" mkdir "%EXE_OUT%"
echo === Build tests (%PLATFORM%) ===
"%BDSBIN%\%DCC%" -Q -B "%ROOT%\tests\mvrCommonTests.dpr" -U"%SRC%;%DUNITX%" -I"%DUNITX%" -N"%DCU_OUT%" -E"%EXE_OUT%" -NS"%NS%" -DDEBUG >"%DCU_OUT%\build.txt" 2>&1
set "RC=%ERRORLEVEL%"
REM The library must build without warnings or hints of its own (DUnitX's are not ours).
findstr /C:"Error" /C:"Fatal" /C:"Warning" /C:"Hint" "%DCU_OUT%\build.txt" | findstr /I "mvr\." && set "RC=1"
if not "%RC%"=="0" (
  type "%DCU_OUT%\build.txt"
  echo FAILED: build %PLATFORM%
  set "FAILED=1"
  exit /b 0
)
echo === Run tests (%PLATFORM%) ===
"%EXE_OUT%\mvrCommonTests.exe" --exitbehavior:Continue
if errorlevel 1 (
  echo FAILED: tests %PLATFORM%
  set "FAILED=1"
)
exit /b 0
