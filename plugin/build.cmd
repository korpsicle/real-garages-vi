@echo off
rem Builds rgvi-jammer.asi, rgvi-loadout.asi, rgvi-perf.asi, rgvi-phone.asi and the phone host rgvi-phone-host.exe (needs VS Build Tools,
rem Rust and the VISE SDK beside this repo, at ..\..\VISE).
rem Stops at the first one that fails. plugin\build.cmd plugins, or host, builds only those (they can run side by side).
if "%~1"=="host" goto host
call "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul
cd /d "%~dp0"
if not exist build mkdir build
cl /nologo /std:c++20 /EHsc /O2 /LD /W4 /I "%~dp0..\..\VISE\sdk\include" rgvi_jammer.cpp /Fo:build\ /Fe:build\rgvi-jammer.asi || exit /b 1
cl /nologo /std:c++20 /EHsc /O2 /LD /W4 /I "%~dp0..\..\VISE\sdk\include" rgvi_loadout.cpp /Fo:build\ /Fe:build\rgvi-loadout.asi || exit /b 1
cl /nologo /std:c++20 /EHsc /O2 /LD /W4 /I "%~dp0..\..\VISE\sdk\include" rgvi_perf.cpp /Fo:build\ /Fe:build\rgvi-perf.asi || exit /b 1
cl /nologo /O2 /W4 /WX /std:c11 /MT /LD /D_CRT_SECURE_NO_WARNINGS /I "%~dp0..\..\VISE\sdk\include" rgvi_phone.c /Fo:build\ /Fe:build\rgvi-phone.asi /link kernel32.lib user32.lib || exit /b 1
if "%~1"=="plugins" exit /b 0
:host
if not exist "%~dp0build" mkdir "%~dp0build"
rem No folder names of this PC in the exe (Rust puts source paths in it)
set "RUSTFLAGS=--remap-path-prefix=%USERPROFILE%=user --remap-path-prefix=%~dp0..=repo"
cd /d "%~dp0..\phone\host"
cargo build --release --locked || exit /b 1
copy /y target\release\rgvi-phone-host.exe "%~dp0build\" >nul || exit /b 1
