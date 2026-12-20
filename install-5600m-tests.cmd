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
rem   3. the recovery task is created, 4. pnputil /add-driver
rem Needs the ORIGINAL 26.12.1 kernel in the base folder (checked). Afterwards the normal Falcon install-auto restores its own files.
rem Set DRYRUN=1 to only print what would be done (no copy, no certificate, no pnputil).
setlocal EnableExtensions
rem the packages, the certificate and the staging folder live in test-5600m\
set "HERE=%~dp0test-5600m\"
set "VARIANT=%~1"
set "AMDDIR=%~2"
if not defined AMDDIR set "AMDDIR=C:\AMD\AMD-Software-Installer\Packages\Drivers\Display2\WT6A_INF"

set "TASKNAME=Falcon5600MTestRecovery"
set "RDIR=C:\ProgramData\Falcon5600MTest"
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
echo [1/4] Replacing amdgcf.dat, .inf and .cat in %STAGE% ^(like install-auto.ps1^)...
call :run copy /y "%GCF%" "%BASE%\amdgcf.dat"
if errorlevel 1 (echo [ERROR] could not copy amdgcf.dat & exit /b 1)
call :run copy /y "%INF%" "%STAGE%\%InfName%.inf"
if errorlevel 1 (echo [ERROR] could not copy the .inf & exit /b 1)
call :run copy /y "%CAT%" "%STAGE%\%InfName%.cat"
if errorlevel 1 (echo [ERROR] could not copy the .cat & exit /b 1)

echo [2/4] Installing the Falcon certificate...
call :run certutil -f -addstore Root "%HERE%Project Falcon.cer"
if errorlevel 1 (echo [ERROR] certutil -addstore Root failed & exit /b 1)
call :run certutil -f -addstore TrustedPublisher "%HERE%Project Falcon.cer"
if errorlevel 1 (echo [ERROR] certutil -addstore TrustedPublisher failed & exit /b 1)

echo [3/4] Arming automatic recovery ^(scheduled task, runs as SYSTEM^)...
call :run schtasks /delete /tn %TASKNAME% /f
if not defined DRYRUN if not exist "%RDIR%" mkdir "%RDIR%"
call :run copy /y "%HERE%recovery-5600m-test.cmd" "%RDIR%\recovery.cmd"
if errorlevel 1 (echo [ERROR] could not copy the recovery script & exit /b 1)
call :run schtasks /create /tn %TASKNAME% /xml "%HERE%recovery-task.xml" /f
if errorlevel 1 (echo [ERROR] could not create the recovery task - not installing the driver & exit /b 1)
echo       THIS IS A TEST: 1 minute after this install ^(or 1 minute after every boot^) the test driver is
echo       removed again and the PC restarts by itself - whether the picture works or not. Do not touch anything.
echo       Log: %RDIR%\recovery.log

echo       Installing variant '%VARIANT%' ^(pnputil^)...
call :run pnputil /add-driver "%STAGE%\%InfName%.inf" /install
if %errorlevel% neq 0 if %errorlevel% neq 3010 echo [WARN] pnputil returned exit code %errorlevel% ^(see the output above^).

echo [4/4] Done. Restart the computer.
echo       Report to the developer whether the picture appeared ^(and for how long^) before the PC restarted.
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
