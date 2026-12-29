@echo off
setlocal
cd /d "%~dp0"
if not exist build\Skyfall.exe exit /b 1
start "" /wait "build\Skyfall.exe" --self-test
if errorlevel 1 (
  echo FAILED. Verify your Windows SDK, graphics drivers and desktop session.
  exit /b 1
)
echo PASS. Found both dialogs and verified Direct2D and DirectWrite pixels on the D3D11 surface.
exit /b 0
