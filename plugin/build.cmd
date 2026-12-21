@echo off
rem Builds rgvi-jammer.asi and rgvi-loadout.asi (needs VS Build Tools and the VISE SDK beside this repo, at ..\..\VISE).
call "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul
cd /d "%~dp0"
if not exist build mkdir build
cl /nologo /std:c++20 /EHsc /O2 /LD /W4 /I "%~dp0..\..\VISE\sdk\include" rgvi_jammer.cpp /Fo:build\ /Fe:build\rgvi-jammer.asi
cl /nologo /std:c++20 /EHsc /O2 /LD /W4 /I "%~dp0..\..\VISE\sdk\include" rgvi_loadout.cpp /Fo:build\ /Fe:build\rgvi-loadout.asi
