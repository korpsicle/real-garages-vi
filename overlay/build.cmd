@echo off
setlocal
rem Standalone build script for the opt-in Real Garages VI WebView2 overlay:
rem   build\rgvi-overlay.asi
rem   build\rgvi-overlay\rgvi-overlay-host.exe
rem   build\rgvi-overlay\ui\...
rem
rem Prerequisites:
rem   - Visual Studio Build Tools (x64 C++20)
rem   - VISE SDK at ..\..\VISE\sdk\include (or set VISE_SDK_INCLUDE)
rem   - Microsoft.Web.WebView2 SDK path set in WEBVIEW2_DIR
rem     (supports both NuGet layout build\native\{include,x64} and flat {include,lib\x64})

if not defined VISE_SDK_INCLUDE set "VISE_SDK_INCLUDE=%~dp0..\..\VISE\sdk\include"
if not exist "%VISE_SDK_INCLUDE%\vise.h" (
    echo Error: VISE SDK header vise.h not found at "%VISE_SDK_INCLUDE%"
    echo Set VISE_SDK_INCLUDE to your VISE sdk\include directory.
    exit /b 1
)

if not defined WEBVIEW2_DIR (
    echo Error: WEBVIEW2_DIR is not set.
    echo Set WEBVIEW2_DIR to your extracted Microsoft.Web.WebView2 SDK directory.
    exit /b 1
)

set "WV2_INC="
set "WV2_LIB="
if exist "%WEBVIEW2_DIR%\build\native\include\WebView2.h" (
    set "WV2_INC=%WEBVIEW2_DIR%\build\native\include"
    set "WV2_LIB=%WEBVIEW2_DIR%\build\native\x64"
) else if exist "%WEBVIEW2_DIR%\include\WebView2.h" (
    set "WV2_INC=%WEBVIEW2_DIR%\include"
    set "WV2_LIB=%WEBVIEW2_DIR%\lib\x64"
) else (
    echo Error: WebView2.h not found under "%WEBVIEW2_DIR%"
    exit /b 1
)

set "VSDIR="
for /f "usebackq delims=" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSDIR=%%i"
if not defined VSDIR (
    echo Error: Visual Studio C++ build tools were not found.
    exit /b 1
)

call "%VSDIR%\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1

cd /d "%~dp0"
if not exist build\obj mkdir build\obj
if not exist build\rgvi-overlay mkdir build\rgvi-overlay

echo [1/3] Building rgvi-overlay.asi...
cl /nologo /std:c++20 /EHsc /O2 /LD /W4 /D_CRT_SECURE_NO_WARNINGS /I "%VISE_SDK_INCLUDE%" plugin\rgvi_overlay.cpp /Fo:build\obj\ /Fe:build\rgvi-overlay.asi || exit /b 1

echo [2/3] Building rgvi-overlay-host.exe...
cl /nologo /std:c++20 /EHsc /O2 /MT /W4 /DUNICODE /D_UNICODE /I "%WV2_INC%" host\main.cpp /Fo:build\obj\ /Fe:build\rgvi-overlay\rgvi-overlay-host.exe /link /SUBSYSTEM:WINDOWS /LIBPATH:"%WV2_LIB%" WebView2LoaderStatic.lib d3d11.lib dcomp.lib dxgi.lib ole32.lib user32.lib shell32.lib advapi32.lib shlwapi.lib || exit /b 1

echo [3/3] Staging UI assets...
xcopy /E /I /Y /Q ui build\rgvi-overlay\ui >nul || exit /b 1

echo.
echo Build complete:
echo   build\rgvi-overlay.asi            -^> copy to plugins\
echo   build\rgvi-overlay\               -^> copy folder to plugins\rgvi-overlay\
endlocal
