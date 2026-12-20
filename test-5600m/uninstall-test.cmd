@echo off
rem Removes the 5600M test packages from the driver store (run as Administrator).
rem
rem   uninstall-test.cmd             only lists the test packages found in C:\Windows\INF
rem   uninstall-test.cmd /remove     deletes them (pnputil /delete-driver ... /uninstall /force)
rem
rem A test package is an oemNN.inf that is a Falcon package (";; falcon") and sets KMD_EnableDceVmSupport=1.
rem After /remove the 5600M has no AMD driver until you install the normal Falcon package
rem (drivers\install-auto.ps1 / install-manually.cmd). Do this from Safe mode if the screen stays white.
rem Set DRYRUN=1 to skip the Administrator check and the deletion.
setlocal EnableExtensions
set "FOUND=0"
for /f "delims=" %%f in ('findstr /m /c:"HKR,,KMD_EnableDceVmSupport,%%REG_DWORD%%,1" "C:\Windows\INF\oem*.inf" 2^>nul') do (
    findstr /m /c:";; falcon" "%%f" >nul 2>&1
    if not errorlevel 1 (
        set /a FOUND+=1
        findstr /m /c:"HKR,,KMD_BackingStoreMgrEnabled,%%REG_DWORD%%,0" "%%f" >nul 2>&1
        if errorlevel 1 (echo   %%~nxf   DceVm=1) else (echo   %%~nxf   DceVm=1, BackingStoreMgr=0)
        if /I "%~1"=="/remove" (
            if defined DRYRUN (
                echo   ^> pnputil /delete-driver %%~nxf /uninstall /force   ^(dry run^)
            ) else (
                pnputil /delete-driver "%%~nxf" /uninstall /force
            )
        )
    )
)
if "%FOUND%"=="0" (
    echo No test package found in the driver store.
    exit /b 0
)
if /I not "%~1"=="/remove" echo Nothing changed. Run with /remove to delete the listed packages.
exit /b 0
