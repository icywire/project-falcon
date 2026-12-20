@echo off
rem Automatic recovery for the 5600M test drivers.
rem Started by the scheduled task "Falcon5600MTestRecovery" (SYSTEM, no user needed) from
rem %ProgramData%\Falcon5600MTest\recovery.cmd, 1 minute after the install or 1 minute after boot.
rem
rem Always (the package is only a test, success or not) it:
rem   1. removes the test packages from the driver store (pnputil /delete-driver ... /uninstall /force);
rem      Windows then uses the best remaining driver (e.g. the normal Falcon package) or Microsoft Basic Display
rem   2. deletes the scheduled task
rem   3. restarts the computer
rem A test package is an oemNN.inf that is a Falcon package (";; falcon") and sets KMD_EnableDceVmSupport=1.
rem Log: %ProgramData%\Falcon5600MTest\recovery.log      Set DRYRUN=1 to only print what would be done.
setlocal EnableExtensions
set "DIR=%~dp0"
set "LOG=%DIR%recovery.log"
set "TASK=Falcon5600MTestRecovery"
call :log recovery started

set "N=0"
for /f "delims=" %%f in ('findstr /m /c:"HKR,,KMD_EnableDceVmSupport,%%REG_DWORD%%,1" "%SystemRoot%\INF\oem*.inf" 2^>nul') do (
    findstr /m /c:";; falcon" "%%f" >nul 2>&1
    if not errorlevel 1 (
        call :log removing test package %%~nxf
        call :run pnputil /delete-driver "%%~nxf" /uninstall /force
        set /a N+=1
    )
)
call :log removed %N% test package^(s^)
call :run schtasks /delete /tn %TASK% /f
if "%N%"=="0" (
    call :log nothing to restart
    exit /b 0
)
call :run pnputil /scan-devices
call :log restarting in 20 seconds
call :run shutdown /r /t 20 /c "5600M test driver has been removed (test finished), restarting"
exit /b 0

:log
>>"%LOG%" echo [%date% %time%] %*
if defined DRYRUN echo [log] %*
exit /b 0

:run
>>"%LOG%" echo [%date% %time%]   ^> %*
if defined DRYRUN (echo   ^> %* & exit /b 0)
%* >>"%LOG%" 2>&1
exit /b %errorlevel%
