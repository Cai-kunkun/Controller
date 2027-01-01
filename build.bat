@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Controller Flutter Build

rem ============================================================
rem  Controller Flutter interactive build script (Windows)
rem  Usage: double-click in the project root, or run build.bat
rem  Asks y/n for each build target, then runs flutter build.
rem ============================================================

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
pushd "%ROOT%" >nul 2>nul
if errorlevel 1 (
  echo [ERROR] Cannot enter the script directory.
  exit /b 1
)

if not exist "pubspec.yaml" (
  echo [ERROR] pubspec.yaml not found. Run this script from the Flutter project root.
  popd >nul
  exit /b 1
)

rem ---- Locate Flutter ----
set "FLUTTER_CMD="
if defined FLUTTER_BIN (
  if exist "%FLUTTER_BIN%" set "FLUTTER_CMD=%FLUTTER_BIN%"
)
if not defined FLUTTER_CMD if defined FLUTTER_ROOT (
  if exist "%FLUTTER_ROOT%\bin\flutter.bat" set "FLUTTER_CMD=%FLUTTER_ROOT%\bin\flutter.bat"
)
if not defined FLUTTER_CMD (
  for /f "delims=" %%F in ('where flutter.bat 2^>nul') do (
    if not defined FLUTTER_CMD set "FLUTTER_CMD=%%F"
  )
)
if not defined FLUTTER_CMD (
  for %%D in ("%LOCALAPPDATA%\flutter\bin\flutter.bat" "C:\flutter\bin\flutter.bat" "C:\src\flutter\bin\flutter.bat" "%USERPROFILE%\flutter\bin\flutter.bat" "D:\flutter\bin\flutter.bat" "E:\flutter\bin\flutter.bat" "F:\tools\flutter\bin\flutter.bat") do (
    if not defined FLUTTER_CMD if exist "%%~fD" set "FLUTTER_CMD=%%~fD"
  )
)
if not defined FLUTTER_CMD (
  echo [ERROR] Flutter not found. Add flutter to PATH or set FLUTTER_ROOT / FLUTTER_BIN.
  popd >nul
  exit /b 1
)

echo ============================================================
echo   Controller Flutter interactive build script
echo ============================================================
echo Project : %ROOT%
echo Flutter : %FLUTTER_CMD%
echo Platform: windows
echo.
echo Answer y to build a target, n to skip.

set "BUILD_WIN=0"
set "BUILD_WEB=0"
set "BUILD_ANDROID=0"

echo.
echo [1/3] Windows desktop app
echo       command: flutter build windows --release --no-pub
call :ask_yesno "  Build Windows desktop app?" BUILD_WIN 0
echo.
echo [2/3] Web
echo       command: flutter build web --release --no-pub
call :ask_yesno "  Build Web version?" BUILD_WEB 0
echo.
echo [3/3] Android APK
echo       command: flutter build apk --release --no-pub
call :ask_yesno "  Build Android APK?" BUILD_ANDROID 0

set /a COUNT=0
if "%BUILD_WIN%"=="1" set /a COUNT+=1
if "%BUILD_WEB%"=="1" set /a COUNT+=1
if "%BUILD_ANDROID%"=="1" set /a COUNT+=1

echo.
if %COUNT%==0 (
  echo No target selected. Exiting.
  popd >nul
  exit /b 0
)

echo Selected targets:
if "%BUILD_WIN%"=="1" echo   - Windows desktop app
if "%BUILD_WEB%"=="1" echo   - Web
if "%BUILD_ANDROID%"=="1" echo   - Android APK
call :ask_yesno "  Start building now?" CONFIRM 1
if not "%CONFIRM%"=="1" (
  echo Build cancelled.
  popd >nul
  exit /b 0
)

rem ---- Sync dependencies ----
call :ensure_links
echo.
echo Syncing dependencies: flutter pub get
call :run_flutter pub get
if errorlevel 1 (
  echo.
  echo flutter pub get failed. Retrying after creating plugin links ...
  call :ensure_links
  call :run_flutter pub get
  if errorlevel 1 (
    echo [ERROR] flutter pub get failed. Aborting.
    popd >nul
    exit /b 1
  )
)
call :ensure_links

set "OKCOUNT=0"
set "FAILCOUNT=0"

if "%BUILD_WIN%"=="1" call :build_one "Windows desktop app" "build\windows\x64\runner\Release" build windows --release --no-pub
if "%BUILD_WEB%"=="1" call :build_one "Web" "build\web" build web --release --no-pub
if "%BUILD_ANDROID%"=="1" call :build_one "Android APK" "build\app\outputs\flutter-apk\app-release.apk" build apk --release --no-pub

echo.
echo ==================== Build summary ====================
echo Targets: %COUNT%, succeeded: %OKCOUNT%, failed: %FAILCOUNT%.
popd >nul
if %FAILCOUNT% GTR 0 exit /b 1
exit /b 0

rem ============================================================
rem  Subroutines
rem ============================================================

:ask_yesno
rem %1 = question, %2 = result variable, %3 = default 1/0
setlocal EnableDelayedExpansion
set "DEF=0"
if "%~3"=="1" set "DEF=1"
:ask_yesno_loop
set "ANS="
if "%DEF%"=="1" (
  set /p "ANS=%~1 (Y/n): "
) else (
  set /p "ANS=%~1 (y/N): "
)
if not defined ANS goto :ask_yesno_eof
set "ANS=!ANS: =!"
if /i "!ANS!"=="y" goto :ask_yesno_yes
if /i "!ANS!"=="yes" goto :ask_yesno_yes
if /i "!ANS!"=="n" goto :ask_yesno_no
if /i "!ANS!"=="no" goto :ask_yesno_no
echo   Please answer y or n.
goto :ask_yesno_loop
:ask_yesno_yes
endlocal & set "%~2=1" & exit /b 0
:ask_yesno_no
endlocal & set "%~2=0" & exit /b 0
:ask_yesno_eof
endlocal & set "%~2=%DEF%" & exit /b 0

:run_flutter
echo.
echo ^> "%FLUTTER_CMD%" %*
call "%FLUTTER_CMD%" %*
exit /b %errorlevel%

:ensure_links
rem Windows without Developer Mode cannot create symlinks.
rem Try a symbolic link first, then fall back to a directory junction.
if not exist ".flutter-plugins-dependencies" exit /b 0
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='SilentlyContinue'; $deps=Join-Path (Get-Location) '.flutter-plugins-dependencies'; if(Test-Path -LiteralPath $deps){ $j=Get-Content -LiteralPath $deps -Raw -Encoding UTF8 | ConvertFrom-Json; $dir=Join-Path (Get-Location) 'windows\flutter\ephemeral\.plugin_symlinks'; New-Item -ItemType Directory -Force -Path $dir | Out-Null; foreach($p in $j.plugins.windows){ $t=([string]$p.path).TrimEnd('\','/'); $l=Join-Path $dir ([string]$p.name); if(-not (Test-Path -LiteralPath $l)){ try { New-Item -ItemType SymbolicLink -Path $l -Target $t -ErrorAction Stop | Out-Null } catch { New-Item -ItemType Junction -Path $l -Target $t -ErrorAction SilentlyContinue | Out-Null } } } }" >nul 2>nul
exit /b 0

:build_one
rem %1 = title, %2 = output path, %3.. = flutter args
set "B_TITLE=%~1"
set "B_OUT=%~2"
echo.
echo ------------------------------------------------------------
echo Building: %B_TITLE%
echo ------------------------------------------------------------
call :run_flutter %3 %4 %5 %6 %7
if errorlevel 1 (
  echo [FAILED] %B_TITLE%
  set /a FAILCOUNT+=1
) else (
  echo [OK] %B_TITLE%
  if exist "%ROOT%\%B_OUT%" echo        Output: %ROOT%\%B_OUT%
  set /a OKCOUNT+=1
)
exit /b 0
