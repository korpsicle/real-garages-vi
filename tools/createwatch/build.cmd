@echo off
rem Builds rgvi-createwatch.asi (dev only; needs VS Build Tools and VISE beside this repo).
call "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul
cd /d "%~dp0"
if not exist build mkdir build
cl /nologo /std:c++20 /EHsc /O2 /LD /W4 /I "%~dp0..\..\..\VISE\sdk\include" /I "%~dp0..\..\..\VISE\core\include" rgvi_createwatch.cpp /Fo:build\ /Fe:build\rgvi-createwatch.asi
