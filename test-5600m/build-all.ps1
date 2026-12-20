<#
.SYNOPSIS
    Builds both 5600M test packages (original AMD kernel) into test-5600m\out\.

.DESCRIPTION
    dcevm      : original 26.12.1 kernel + amdgcf.dat (7360:41) + KMD_EnableDceVmSupport=1 in the .inf
    dcevm_bsm  : the same + KMD_BackingStoreMgrEnabled=0

    Needs the unpacked official AMD package (Display2\WT6A_INF) and the Windows SDK/WDK (Inf2Cat, signtool).
    Uses only the files of this folder (copies of the dev\ tools, the Falcon certificate, the ORIGINAL .inf).
    Nothing in dev\ or drivers\ is read or changed.
#>
[CmdletBinding()]
param(
    [string]$AmdDir = 'C:\AMD\AMD-Software-Installer\Packages\Drivers\Display2\WT6A_INF',
    [string]$AmdVersion = '26.12.1'
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
foreach ($s in 'navi_5600m_dcevm', 'navi_5600m_dcevm_bsm') {
    Write-Host "=== $s ===" -ForegroundColor Cyan
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here 'build-driver.ps1') `
        -Series $s -AmdDir $AmdDir -OriginalInf (Join-Path $here 'u0206915_original.inf') -AmdVersion $AmdVersion
    if ($LASTEXITCODE -ne 0) { throw "build of $s failed (exit code $LASTEXITCODE)" }
}
Write-Host ''
Write-Host 'Done. Output:' -ForegroundColor Green
Get-ChildItem (Join-Path $here 'out') -Directory | ForEach-Object { Write-Host "  $($_.FullName)" }
