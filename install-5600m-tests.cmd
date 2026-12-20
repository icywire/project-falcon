@echo off
rem Installs one of the two 5600M test packages (run as Administrator on the machine with the 5600M).
rem
rem   install-5600m-tests.cmd                 menu: [1] dcevm   [2] dcevm + bsm
rem   install-5600m-tests.cmd 1  [AmdDir]     = dcevm      (KMD_EnableDceVmSupport=1)
rem   install-5600m-tests.cmd 2  [AmdDir]     = dcevm_bsm  (KMD_EnableDceVmSupport=1 + KMD_BackingStoreMgrEnabled=0)
rem   (the names dcevm / dcevm_bsm work as arguments too)
rem
rem Works like drivers\install-auto.ps1, on the unpacked AMD package in C:\AMD\...\WT6A_INF (or [AmdDir]):
rem   1. amdgcf.dat of the variant replaces the one in the base folder, the variant's .inf and .cat are copied next to it
rem   2. the Falcon certificate is installed
rem   3. pnputil /add-driver, then a 60 s countdown: closing the window keeps the driver, otherwise it is removed + restart
rem Needs the ORIGINAL 26.12.1 kernel in the base folder (checked). Afterwards the normal Falcon install-auto restores its own files.
rem Set DRYRUN=1 to only print what would be done (no copy, no certificate, no pnputil).
setlocal EnableExtensions
rem the packages, the certificate and the staging folder live in test-5600m\
set "HERE=%~dp0test-5600m\"
set "VARIANT=%~1"
set "AMDDIR=%~2"
if not defined AMDDIR set "AMDDIR=C:\AMD\AMD-Software-Installer\Packages\Drivers\Display2\WT6A_INF"

if "%VARIANT%"=="1" set "VARIANT=dcevm"
if "%VARIANT%"=="2" set "VARIANT=dcevm_bsm"
if not defined VARIANT call :menu
if not defined VARIANT exit /b 0
if /I not "%VARIANT%"=="dcevm" if /I not "%VARIANT%"=="dcevm_bsm" (
    echo Usage: %~nx0 [1^|2^|dcevm^|dcevm_bsm] [AmdDir]
    exit /b 1
)
if not defined DRYRUN (
    net session >nul 2>&1
    if errorlevel 1 (
        echo [ERROR] Run this as Administrator.
        exit /b 1
    )
)

set "PKG=%HERE%out\navi_5600m_%VARIANT%"
if not exist "%PKG%\metadata.ini" (
    echo [ERROR] %PKG%\metadata.ini not found - run test-5600m\build-all.ps1 first.
    exit /b 1
)
set "InfName="
set "BaseFolder="
for /f "usebackq tokens=1,* delims==" %%a in (`findstr /b /c:"InfName=" /c:"BaseFolder=" "%PKG%\metadata.ini"`) do set "%%a=%%b"
if not defined InfName (echo [ERROR] InfName missing in metadata.ini & exit /b 1)
if not defined BaseFolder (echo [ERROR] BaseFolder missing in metadata.ini & exit /b 1)

set "INF=%PKG%\%InfName%.inf"
set "CAT=%PKG%\%InfName%.cat"
set "GCF=%PKG%\amdgcf.dat"
for %%f in ("%INF%" "%CAT%" "%GCF%" "%HERE%Project Falcon.cer") do (
    if not exist "%%~f" (
        echo [ERROR] Missing %%~f
        exit /b 1
    )
)

rem sanity: the variant must really contain its key(s)
findstr /c:"HKR,,KMD_EnableDceVmSupport,%%REG_DWORD%%,1" "%INF%" >nul
if errorlevel 1 (echo [ERROR] KMD_EnableDceVmSupport=1 is missing in this .inf & exit /b 1)
findstr /c:"HKR,,KMD_BackingStoreMgrEnabled,%%REG_DWORD%%,0" "%INF%" >nul
if errorlevel 1 (set "HASBSM=") else (set "HASBSM=1")
if /I "%VARIANT%"=="dcevm_bsm" if not defined HASBSM (echo [ERROR] KMD_BackingStoreMgrEnabled=0 is missing in this .inf & exit /b 1)
if /I "%VARIANT%"=="dcevm" if defined HASBSM (echo [ERROR] this .inf unexpectedly contains KMD_BackingStoreMgrEnabled=0 & exit /b 1)

rem like install-auto.ps1: the files are replaced inside the unpacked AMD package (the catalog covers them)
set "STAGE=%AMDDIR%"
set "BASE=%STAGE%\%BaseFolder%"
if not exist "%BASE%\amdkmdag.sys" (
    echo [ERROR] Base folder not found: %BASE%  ^(unpack the official AMD driver first^)
    exit /b 1
)
rem the test needs the ORIGINAL 26.12.1 kernel (major version 32); the normal 5600M package leaves 22.6.1 ^(30^) there
powershell -NoProfile -Command "if ((Get-Item -LiteralPath '%BASE%\amdkmdag.sys').VersionInfo.FileMajorPart -ne 32) { exit 1 }"
if errorlevel 1 (
    echo [ERROR] %BASE%\amdkmdag.sys is not the original 26.12.1 kernel ^(an older Falcon package replaced it^).
    echo         Restore the official AMD driver files first.
    exit /b 1
)
echo [1/3] Replacing amdgcf.dat, .inf and .cat in %STAGE% ^(like install-auto.ps1^)...
call :run copy /y "%GCF%" "%BASE%\amdgcf.dat"
if errorlevel 1 (echo [ERROR] could not copy amdgcf.dat & exit /b 1)
call :run copy /y "%INF%" "%STAGE%\%InfName%.inf"
if errorlevel 1 (echo [ERROR] could not copy the .inf & exit /b 1)
call :run copy /y "%CAT%" "%STAGE%\%InfName%.cat"
if errorlevel 1 (echo [ERROR] could not copy the .cat & exit /b 1)

echo [2/3] Installing the Falcon certificate...
call :run certutil -f -addstore Root "%HERE%Project Falcon.cer"
if errorlevel 1 (echo [ERROR] certutil -addstore Root failed & exit /b 1)
call :run certutil -f -addstore TrustedPublisher "%HERE%Project Falcon.cer"
if errorlevel 1 (echo [ERROR] certutil -addstore TrustedPublisher failed & exit /b 1)

echo [3/3] READ THIS BEFORE THE INSTALL:
echo.
echo       This is a TEST driver. After it is installed this window counts down 60 seconds.
echo         - If you HAVE A PICTURE: CLOSE THIS WINDOW during the countdown. The removal is cancelled
echo           and the test driver stays installed.
echo         - If the screen is WHITE or black: do nothing. After 60 seconds the script removes the
echo           test driver and restarts the PC by itself.
echo       Do not restart the PC manually.
echo.
if not defined DRYRUN pause

echo       Installing variant '%VARIANT%' ^(pnputil^)...
call :run pnputil /add-driver "%STAGE%\%InfName%.inf" /install
set "PNP=%errorlevel%"
if not "%PNP%"=="0" if not "%PNP%"=="3010" echo [WARN] pnputil returned exit code %PNP% ^(see the output above^).

echo.
echo Installation finished ^(pnputil exit code %PNP%^). If you can see this: you have a picture - close this window now
echo to keep the test driver. Otherwise it is removed in 60 seconds and the PC restarts.
if defined DRYRUN (echo   ^(dry run: countdown skipped^)) else for /l %%i in (60,-10,10) do (echo   %%i seconds left... & ping -n 11 127.0.0.1 >nul)

echo Removing the test driver...
set "N=0"
for /f "delims=" %%f in ('findstr /m /c:"HKR,,KMD_EnableDceVmSupport,%%REG_DWORD%%,1" "%SystemRoot%\INF\oem*.inf" 2^>nul') do (
    findstr /m /c:";; falcon" "%SystemRoot%\INF\%%~nxf" >nul 2>&1
    if not errorlevel 1 (
        call :run pnputil /delete-driver "%%~nxf" /uninstall /force
        set /a N+=1
    )
)
echo Removed %N% test package^(s^).
if "%N%"=="0" exit /b 0
call :run shutdown /r /t 20 /c "5600M test driver removed - restarting"
echo The PC restarts in 20 seconds ^(shutdown /a cancels it^).
exit /b 0

:menu
set /a TRIES+=1
if %TRIES% gtr 5 (echo Too many invalid answers, quitting. & exit /b 0)
echo.
echo  5600M test packages (original AMD kernel 26.12.1, signed with the Falcon certificate)
echo.
echo    [1] dcevm      KMD_EnableDceVmSupport = 1
echo    [2] dcevm+bsm  KMD_EnableDceVmSupport = 1  and  KMD_BackingStoreMgrEnabled = 0
echo    [Q] quit
echo.
set "SEL="
set /p "SEL=Select 1, 2 or Q: "
if not defined SEL goto :menu
set "SEL=%SEL: =%"
if "%SEL%"=="1" (set "VARIANT=dcevm" & exit /b 0)
if "%SEL%"=="2" (set "VARIANT=dcevm_bsm" & exit /b 0)
if /I "%SEL%"=="Q" exit /b 0
goto :menu

:run
echo   ^> %*
if defined DRYRUN exit /b 0
%*
exit /b %errorlevel%
