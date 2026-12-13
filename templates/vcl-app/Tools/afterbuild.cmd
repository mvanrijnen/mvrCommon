@echo off
rem Called after every build of MyApp (PostBuildEvent in MyApp.dproj):
rem   %1 = configuration (Debug or Release)
rem   %2 = full path of the built MyApp.exe
rem
rem In the repository this file is empty and stays empty. Fill it locally, for example to copy the exe to a
rem network share. To keep local changes out of commits:
rem   git update-index --skip-worktree Tools/afterbuild.cmd
rem
rem Example:
rem   if /i "%~1"=="Release" copy /Y "%~2" "\\server\share\MyApp\"
exit /b 0
