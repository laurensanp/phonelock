@echo off
rem Builds phonelock.dll, phoneguard.exe, btscan.exe and selftest.exe into out\. Needs Visual Studio (C++ workload).
setlocal
cd /d "%~dp0"
if not defined VCINSTALLDIR (
  for /f "usebackq delims=" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do call "%%i\VC\Auxiliary\Build\vcvars64.bat" >nul 2>nul
)
if not exist out mkdir out
set CL=/nologo /EHsc /O2 /W4 /WX /MT /Isrc /Foout\ /Feout\
cl /LD src\phonelock.cpp /link /DEF:src\phonelock.def ole32.lib || exit /b 1
cl src\phoneguard.cpp /link /SUBSYSTEM:WINDOWS || exit /b 1
cl tools\btscan.cpp || exit /b 1
cl tools\selftest.cpp || exit /b 1
