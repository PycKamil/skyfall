@echo off
setlocal
cd /d "%~dp0"
if /i "%VSCMD_ARG_TGT_ARCH%"=="x64" (
  where cl.exe >nul 2>nul && where nmake.exe >nul 2>nul && goto ready
)
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" goto missing
for /f "usebackq tokens=*" %%I in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSROOT=%%I"
if not defined VSROOT goto missing
call "%VSROOT%\Common7\Tools\VsDevCmd.bat" -no_logo -arch=x64 -host_arch=x64
if errorlevel 1 exit /b 1
:ready
if not exist build mkdir build
nmake.exe /nologo /f Makefile %*
if errorlevel 1 exit /b 1
exit /b 0
:missing
echo Install Visual Studio 2022 or newer with Desktop development with C++ and Windows SDK.
exit /b 1
