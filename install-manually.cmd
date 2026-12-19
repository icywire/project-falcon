@echo off
setlocal
chcp 65001 >nul 2>&1

:: Must be started as administrator by the user (right-click -> Run as administrator).
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo.
    powershell -NoProfile -Command "Write-Host ' This installer must be run as Administrator.' -ForegroundColor Red"
    echo.
    echo    1. Close this window.
    echo    2. Right-click install-manually.cmd and choose "Run as administrator".
    echo.
    pause
    exit /b 5
)

:: ---------------------------------------------------------------------------
:: Each series lives in its own folder under drivers\ and holds only the latest
:: driver:
::   drivers\navi          .inf + .cat + patched amdgcf.dat
::   drivers\navi_5600m    .inf + .cat + amdkmdag_30.0.21030.1003.sys.xz (22.6.1 kernel)
::   drivers\polaris_vega  .inf + .cat
:: The .inf/.cat base name is detected automatically (one .inf per folder).
:: ---------------------------------------------------------------------------

:Menu
set "SRC="
set "DST="
set "BASEFOLDER="
set "RELNOTES="
set "KERNELFILE="
set "DATFILE="
set "KERNELVER="
:: Optional argument: navi, navi_5600m or polaris_vega (skips the menu; used by scripts\install-auto.ps1)
if /i "%~1"=="navi" goto Select_Navi
if /i "%~1"=="navi_5600m" goto Select_Navi5600M
if /i "%~1"=="polaris_vega" goto Select_PolarisVega
cls
echo.
echo  Project Falcon - AMD Driver Installer
echo  ____________________________________
echo.
echo  Select driver to install:
echo.
echo    1  Radeon Pro RDNA1 (5000 series) and RDNA2 (6000 series)
echo    2  Radeon Pro 5600M only
echo    3  Radeon Pro Polaris (400/500 series) and Vega
echo.
choice /c 123Q /n /m "  Choose [1, 2, 3] or Q to quit: "
if errorlevel 4 exit /b 0
if errorlevel 3 goto Select_PolarisVega
if errorlevel 2 goto Select_Navi5600M
if errorlevel 1 goto Select_Navi

:Select_Navi
set "SERIESDIR=navi"
goto LoadMeta

:Select_Navi5600M
set "SERIESDIR=navi_5600m"
goto LoadMeta

:Select_PolarisVega
set "SERIESDIR=polaris_vega"
goto LoadMeta

:: Per-series data (base folder, links, kernel, ...) comes from drivers\<series>\metadata.ini,
:: which dev\build-driver.ps1 generates together with the driver.
:LoadMeta
set "SRC=%~dp0drivers\%SERIESDIR%"
if not exist "%SRC%\metadata.ini" (
    echo.
    echo  ERROR: "%SRC%\metadata.ini" not found - this driver package is not available yet.
    goto :end
)
for /f "usebackq eol=# tokens=1,* delims==" %%A in ("%SRC%\metadata.ini") do set "META_%%A=%%B"
set "SERIES=%META_Title%"
set "DST=C:\AMD\AMD-Software-Installer\Packages\Drivers\%META_DriverSubdir%\WT6A_INF"
set "BASEFOLDER=%META_BaseFolder%"
set "RELNOTES=%META_RelNotesUrl%"
set "DATFILE=%META_AmdGcf%"
set "KERNELFILE=%META_Kernel%"
:: Driver version written to the registry after installation (only for packages with a replaced kernel)
set "KERNELVER=%META_RegistryDriverVersion%"
if not defined BASEFOLDER (
    echo  ERROR: metadata.ini is incomplete ^(BaseFolder / DriverSubdir^).
    goto :end
)
goto Install

:Install
echo.
echo  Selected: %SERIES%
echo.

:: Detect the .inf shipped for this series
set "INFBASE="
for %%F in ("%SRC%\*.inf") do set "INFBASE=%%~nF"
if not defined INFBASE (
    echo ERROR: No .inf file found in "%SRC%".
    goto :end
)
if not exist "%SRC%\%INFBASE%.cat" (
    echo ERROR: Missing "%SRC%\%INFBASE%.cat".
    goto :end
)
if defined KERNELFILE if not exist "%SRC%\%KERNELFILE%" (
    echo ERROR: Missing "%SRC%\%KERNELFILE%".
    goto :end
)
if defined DATFILE if not exist "%SRC%\%DATFILE%" (
    echo ERROR: Missing "%SRC%\%DATFILE%".
    goto :end
)

:: Verify base driver is present
if not exist "%DST%\%BASEFOLDER%" (
    echo ERROR: Base driver not found.
    echo.
    echo   AMD Radeon Software must be downloaded and extracted first.
    echo   Download it from:
    echo   %RELNOTES%
    goto :end
)

set "CERT=%~dp0drivers"

echo [1/3] Copying driver files...
more "%SRC%\%INFBASE%.inf" > "%DST%\%INFBASE%.inf" || goto :error
copy /y "%SRC%\%INFBASE%.cat" "%DST%\" >nul || goto :error
if defined KERNELFILE (
    "%~dp0dev\xz.exe" -d -k -f "%SRC%\%KERNELFILE%" -c > "%DST%\%BASEFOLDER%\amdkmdag.sys" || goto :error
)
if defined DATFILE (
    copy /y "%SRC%\%DATFILE%" "%DST%\%BASEFOLDER%\amdgcf.dat" >nul || goto :error
)
echo       Done.

echo [2/3] Installing certificate...
certutil -f -addstore Root            "%CERT%\Project Falcon.cer" >nul 2>&1 || goto :error
certutil -f -addstore TrustedPublisher "%CERT%\Project Falcon.cer" >nul 2>&1 || goto :error
echo       Done.

echo [3/3] Installing driver - this sometimes freezes, press Enter after a minute or so...
start /b /w pnputil /add-driver "%DST%\%INFBASE%.inf" /install
echo       Done.

if defined KERNELFILE (
    if defined KERNELVER (
        reg add "HKLM\SYSTEM\ControlSet001\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0000" /v DriverVersion /d "%KERNELVER%" /t REG_SZ /f >nul 2>&1
        echo [+]   Set DriverVersion to %KERNELVER%
    ) else (
        echo [!]   KERNELVER is not set in install-manually.cmd - DriverVersion was NOT written to the registry.
    )
)
goto :end

:error
echo.
echo ERROR: Script failed (step above returned a non-zero exit code).

:end
echo.
pause
exit /b 0
