@echo off
REM Builds and checks mvrCommon. Run it before every push to main and before tools\promote-stable.ps1.
REM   build.cmd                       all steps
REM   build.cmd nolinux               skip the Linux64 compile check
REM   build.cmd notemplate            skip the template check
REM   build.cmd nolinux notemplate    both
REM
REM 1. tests\mvrCommonTests.dpr for Win64 and Win32 (uses every unit; DUnitX ships with RAD Studio) and runs both.
REM 2. Every src\core unit for Linux64 (compile only, no link: the core must stay cross-platform for IPTVGateway).
REM 3. tests\promote-stable.test.ps1: tools\promote-stable.ps1 against scratch repositories in %TEMP%, and
REM    tests\next-version.test.ps1: the texts in the version resource of tools\NextVersion.ps1.
REM 4. Template check: tools\new-project.ps1 generates templates\vcl-app in %TEMP%\mvrCommon-template\TplCheck (linked
REM    to this working copy, no submodule), whose build.cmd builds app and tests with MSBuild without warnings or
REM    hints and runs the tests; then its Tools\i18n.cmd check and a parse check of its Tools\make-release.ps1.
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

REM Third-party code vendored in mvrCommon (see 3thParty\DEPENDENCIES.md): VSoft.YAML for mvr.Core.Config.
set "YAML=%ROOT%\3thParty\VSoft.YAML\Source"
set "SRC=%ROOT%\src\core;%ROOT%\src\win;%ROOT%\src\ui;%YAML%"
set "DUNITX=%DELPHI_ROOT%\source\DunitX"
set "NS=Winapi;System.Win;Vcl;System;Data"
set "FAILED=0"
set "SKIP_LINUX=0"
set "SKIP_TEMPLATE=0"
for %%A in (%*) do call :option %%~A

for %%P in (Win64 Win32) do call :build_tests %%P
if not "%FAILED%"=="0" goto :failed

echo === Test tools\promote-stable.ps1 ===
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%\tests\promote-stable.test.ps1"
if errorlevel 1 goto :failed

echo === Test tools\NextVersion.ps1 ===
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%\tests\next-version.test.ps1" -BdsBin "%BDSBIN%"
if errorlevel 1 goto :failed

if "%SKIP_LINUX%"=="1" goto :template
set "LINUX_DCU=%TEMP%\mvrCommon-dcu\Linux64"
if not exist "%LINUX_DCU%" mkdir "%LINUX_DCU%"
echo === Linux64 compile check of src\core ===
for %%F in ("%ROOT%\src\core\*.pas") do (
  "%BDSBIN%\dcclinux64.exe" -Q -B "%%~fF" -U"%ROOT%\src\core;%YAML%" -I"%YAML%" -N"%LINUX_DCU%" -NS"System" >"%LINUX_DCU%\%%~nF.txt" 2>&1
  if errorlevel 1 set "FAILED=1"
  findstr /C:" Warning: " /C:" Hint: " "%LINUX_DCU%\%%~nF.txt" >nul && set "FAILED=1"
)
REM Every message (errors, warnings, hints) of the Linux64 run; a clean build prints nothing here.
for %%F in ("%ROOT%\src\core\*.pas") do (
  findstr /C:" Error: " /C:" Fatal: " /C:" Warning: " /C:" Hint: " "%LINUX_DCU%\%%~nF.txt"
)
if not "%FAILED%"=="0" goto :failed

:template
if "%SKIP_TEMPLATE%"=="1" goto :done
echo === Template check (templates\vcl-app) ===
set "TPL_DIR=%TEMP%\mvrCommon-template\TplCheck"
REM Remove the junction to this working copy first (rmdir without /s removes only the link), then the rest.
if exist "%TPL_DIR%\3thParty\mvrCommon" rmdir "%TPL_DIR%\3thParty\mvrCommon"
if exist "%TPL_DIR%" rmdir /s /q "%TPL_DIR%"
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%\tools\new-project.ps1" -Name TplCheck -ProjectDir "%TPL_DIR%" -CommonPath "%ROOT%" >"%TEMP%\mvrCommon-template\new-project.txt" 2>&1
if errorlevel 1 goto :template_new_failed
call "%TPL_DIR%\build.cmd"
if errorlevel 1 goto :template_failed
call "%TPL_DIR%\Tools\i18n.cmd" check
if errorlevel 1 goto :template_failed
REM The release script is not run (it would sign with the real certificate); it must parse.
powershell -NoProfile -Command "$e = $null; [void][Management.Automation.Language.Parser]::ParseFile('%TPL_DIR%\Tools\make-release.ps1', [ref]$null, [ref]$e); if ($e) { $e | ForEach-Object { $_.ToString() }; exit 1 }"
if errorlevel 1 goto :template_failed

:done
echo.
echo === mvrCommon OK ===
exit /b 0

:no_dcc
echo ERROR: no dcc64.exe in %BDSBIN%.
exit /b 66

:option
if /I "%~1"=="nolinux" set "SKIP_LINUX=1"
if /I "%~1"=="notemplate" set "SKIP_TEMPLATE=1"
exit /b 0

:template_new_failed
type "%TEMP%\mvrCommon-template\new-project.txt"
:template_failed
echo FAILED: template check
goto :failed

:failed
echo.
echo === mvrCommon FAILED ===
exit /b 1

:resources_failed
type "%DCU_OUT%\brcc.txt"
echo FAILED: test resources %PLATFORM%
set "FAILED=1"
exit /b 0

:build_tests
set "PLATFORM=%~1"
set "DCC=dcc64.exe"
if /I "%PLATFORM%"=="Win32" set "DCC=dcc32.exe"
set "DCU_OUT=%TEMP%\mvrCommon-dcu\%PLATFORM%"
set "EXE_OUT=%ROOT%\.Output\%PLATFORM%\Tests"
if not exist "%DCU_OUT%" mkdir "%DCU_OUT%"
if not exist "%EXE_OUT%" mkdir "%EXE_OUT%"
echo === Build tests (%PLATFORM%) ===
REM dcc does not compile .rc files itself: the test resources (TPinnedDllTests) go through brcc32 first; their paths
REM are relative to the tests folder.
pushd "%ROOT%\tests"
"%BDSBIN%\brcc32.exe" -fo"%ROOT%\tests\PinnedDllTest.res" PinnedDllTest.rc >"%DCU_OUT%\brcc.txt" 2>&1
set "RC=%ERRORLEVEL%"
popd
if not "%RC%"=="0" goto :resources_failed
"%BDSBIN%\%DCC%" -Q -B "%ROOT%\tests\mvrCommonTests.dpr" -U"%SRC%;%DUNITX%" -I"%DUNITX%;%YAML%" -N"%DCU_OUT%" -E"%EXE_OUT%" -NS"%NS%" -DDEBUG >"%DCU_OUT%\build.txt" 2>&1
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
