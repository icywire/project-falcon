<#
.SYNOPSIS
    Builds a Project Falcon driver package from an official (extracted) AMD driver.

.DESCRIPTION
    Steps (series "navi"):
      1. Patch the original AMD .inf with the Falcon changes (device list, ExcludeID,
         falcon_navi registry section, per-device settings).
      2. Patch amdgcf.dat from the AMD package (add the Falcon device IDs, new checksum
         keyed to the patched .inf's ReleaseVersion) via dev\patch-amdgcf.ps1.
      3. Build a staging copy of the AMD package (nothing is written to AmdDir),
         generate the .cat with Inf2Cat (WDK) and sign it with the Falcon certificate.
      4. Verify the catalog (signature + .inf / amdgcf.dat / amdkmdag.sys hashes).
      5. Copy results to drivers\<series> (replacing the previous version).

    Requires: WDK + SDK (dev\install-sdk-wdk.cmd), dev\xz.exe, dev\Project Falcon.pfx.

.PARAMETER Series
    Driver series: navi, navi_5600m or polaris_vega.

.PARAMETER AmdDir
    The WT6A_INF folder of the extracted AMD installer, e.g.
    C:\AMD\AMD-Software-Installer\Packages\Drivers\Display2\WT6A_INF
    (contains exactly one .inf and a B0xxxxx base folder). Never modified.

.PARAMETER OriginalInf
    Original AMD .inf. Default: the single .inf found in AmdDir.

.PARAMETER OutDir
    Output folder. Default: drivers\<series>.

.PARAMETER InfName
    Base name of the output .inf/.cat. Default: the original .inf's name
    (a trailing "_original" is removed).

.PARAMETER InfOnly
    Only patch the .inf and write it to OutDir (no amdgcf, catalog or signing).
    Needs -OriginalInf; AmdDir is not required.

.PARAMETER NoSign
    Build everything but skip signing (the .cat stays unsigned, no catalog verification).

.PARAMETER MetaOnly
    Only (re)write drivers\<series>\metadata.ini (needs -AmdDir and -OriginalInf; no catalog, no signing).

.PARAMETER AmdVersion
    AMD release, e.g. 26.12.1. Stored in metadata.ini; required the first time, then taken over.

.PARAMETER RelNotesUrl
    AMD release notes page for this release (stored in metadata.ini, taken over when omitted).

.PARAMETER DownloadUrl
    Direct link to the AMD installer .exe (stored in metadata.ini, taken over when omitted).

.PARAMETER KeepStaging
    Keep the temporary staging folder (for debugging).

.EXAMPLE
    dev\build-driver.ps1 -Series navi -AmdDir "C:\AMD\AMD-Software-Installer\Packages\Drivers\Display2\WT6A_INF"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('navi_5600m_dcevm', 'navi_5600m_dcevm_bsm')][string]$Series,
    [string]$AmdDir,
    [string]$OriginalInf,
    [string]$OutDir,
    [string]$InfName,
    [string]$PfxPath,
    [string]$PfxPassword = 'falcon',
    [string]$TimestampUrl = 'http://timestamp.digicert.com',
    [switch]$InfOnly,
    [switch]$NoSign,
    [switch]$KeepStaging,
    [switch]$MetaOnly,
    [string]$AmdVersion,
    [string]$RelNotesUrl,
    [string]$DownloadUrl
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$DevDir = $PSScriptRoot
$Root   = Split-Path $DevDir -Parent
# test-5600m copy of dev\build-driver.ps1: everything (tools, certificate, output) stays in this folder.
if (-not $OutDir)  { $OutDir  = Join-Path $DevDir "out\$Series" }
if (-not $PfxPath) { $PfxPath = Join-Path $DevDir 'Project Falcon.pfx' }

function Info($m) { Write-Host "[INFO] $m" }
function Ok($m)   { Write-Host "[OK]   $m" -ForegroundColor Green }
function Warn($m) { Write-Host "[WARN] $m" -ForegroundColor Yellow }
function Fail($m) { throw $m }

# ===========================================================================
# Series definitions (the single source of truth for the Falcon device list)
# ===========================================================================
# Falcon changes shared by every Navi-based series (RDNA1/RDNA2 and the 5600M).
$NaviCommon = @{
        # Manufacturer section that receives the Falcon device lines.
        MfgSection = 'ATI.Mfg.NTamd64.10.0.1..19044'
        # Falcon devices: display name, install section, hardware ID.
        Devices = @(
            @{ N = 'AMD Radeon Pro 5700 XT';     S = 'ati2mtag_Navi10'; H = 'PCI\VEN_1002&DEV_7319&SUBSYS_021B106B&REV_40'; V = '67,59,07,53' }
            @{ N = 'AMD Radeon Pro 5700';        S = 'ati2mtag_Navi10'; H = 'PCI\VEN_1002&DEV_731B&SUBSYS_021A106B&REV_40'; V = '52,2A,06,87' }
            @{ N = 'AMD Radeon Pro 5500M';       S = 'ati2mtag_Navi14'; H = 'PCI\VEN_1002&DEV_7340&SUBSYS_020F106B&REV_40'; V = '59,24,06,D2' }
            @{ N = 'AMD Radeon Pro 5300M';       S = 'ati2mtag_Navi14'; H = 'PCI\VEN_1002&DEV_7340&SUBSYS_0210106B&REV_43'; V = '59,14,06,D0' }
            @{ N = 'AMD Radeon Pro 5500 XT';     S = 'ati2mtag_Navi14'; H = 'PCI\VEN_1002&DEV_7340&SUBSYS_0218106B&REV_41'; V = '67,45,07,51' }
            @{ N = 'AMD Radeon Pro 5300';        S = 'ati2mtag_Navi14'; H = 'PCI\VEN_1002&DEV_7340&SUBSYS_0219106B&REV_47'; V = '52,0E,06,83' }
            @{ N = 'AMD Radeon Pro 5600M';       S = 'ati2mtag_Navi10'; H = 'PCI\VEN_1002&DEV_7360&SUBSYS_021E106B&REV_41'; V = '59,2C,06,D3' }
            @{ N = 'AMD Radeon Pro W5700X';      S = 'ati2mtag_Navi10'; H = 'PCI\VEN_1002&DEV_7310&SUBSYS_0212106B&REV_00'; V = '61,8E,07,36' }
            @{ N = 'AMD Radeon Pro W5500X';      S = 'ati2mtag_Navi14'; H = 'PCI\VEN_1002&DEV_7340&SUBSYS_021D106B&REV_00'; V = '61,7E,07,34' }
            @{ N = 'AMD Radeon Pro W6900X';      S = 'ati2mtag_Navi21'; H = 'PCI\VEN_1002&DEV_73A2&SUBSYS_021F106B&REV_00'; V = '61,A7,07,39' }
            @{ N = 'AMD Radeon Pro W6800X';      S = 'ati2mtag_Navi21'; H = 'PCI\VEN_1002&DEV_73AB&SUBSYS_0220106B&REV_00'; V = '61,9F,07,38' }
            @{ N = 'AMD Radeon Pro W6800X Duo';  S = 'ati2mtag_Navi21'; H = 'PCI\VEN_1002&DEV_73AB&SUBSYS_0222106B&REV_00'; V = '82,4C,08,80' }
            @{ N = 'AMD Radeon PRO W6600X';      S = 'ati2mtag_Navi23'; H = 'PCI\VEN_1002&DEV_73E0&SUBSYS_0224106B&REV_00'; V = '5E,6F,06,F6' }
        )
        # Anchor inside each device section: "AddReg = <RegSection>" goes right before this line.
        AddRegBefore = 'DelReg = ati2mtag_RemoveDeviceSettings'
        # Registry section with the Falcon tweaks; inserted before RegSectionBefore.
        RegSection = 'falcon_navi'
        RegSectionBefore = 'ati2mtag_RemoveDeviceSettings'
        RegLines = @(
            'HKR,,DalDPSkipPowerOff,%REG_DWORD%,1'
            'HKR,,DalFeatureBacklightControl,%REG_DWORD%,0'
            'HKR,,DALNonStandardModesBCD1,%REG_BINARY%,20,48,12,80,00,00,00,60,19,20,12,00,00,00,00,60,23,04,14,40,00,00,00,60,17,92,11,20,00,00,00,60,37,58,22,40,00,00,00,60'
            'HKR,,DalPSRFeatureEnable,%REG_DWORD%,0'
            'HKR,,DisableWorkstation,%REG_DWORD%,1'
            'HKR,,KMD_BootCampPlatform,%REG_DWORD%,1'
            'HKR,,KMD_EnableBrightnessInterface2,%REG_DWORD%,0'
            'HKR,,PP_Apple_Bootcamp_Enable,%REG_DWORD%,1'
            'HKR,,PP_EnableLoadFalconSmcFirmware,%REG_DWORD%,1'
            'HKR,,PP_Falcon_QuickTransition_Enable,%REG_DWORD%,1'
            'HKR,,PP_VariBrightFeatureEnable,%REG_DWORD%,0'
        )
}
# V = value of the card's per-device settings key. The key NAME is the card's obfuscated
# hardware ID, derived with dev\decode-pci-key.ps1 -Encode (see Set-SeriesDevices).

# Splits the device list between the series. Every card belongs to exactly one series, so the
# driver packages exclude each other: the 5600M (Navi12) is only in navi_5600m, and the .inf of
# navi does not list it (the original AMD .inf has no DEV_7360 entry at all).
function Set-SeriesDevices($Config, $Devices) {
    $Config.Devices = @($Devices)
    $ds = [ordered]@{}
    foreach ($d in $Devices) {
        $sec = "$($d.S)_SoftwareDeviceSettings"
        $key = (& (Join-Path $DevDir 'decode-pci-key.ps1') -Encode $d.H).Key
        if (-not $ds.Contains($sec)) { $ds[$sec] = @() }
        $ds[$sec] += ('HKR,,{0}, %REG_BINARY%,{1}' -f $key, $d.V)
    }
    $Config.DeviceSettings = $ds
}

# Falcon changes for the Polaris / Vega series (Radeon Pro 400/500 series, Vega, Vega II).
# Same convention as navi: device lines + per-card key, ExcludeID removed, AddReg of a falcon_*
# section in each device section. Unlike Navi, the original .inf has no section for the Radeon Pro
# Vega 16/20 (Vega12, DEV_69AF), so it is cloned from the Radeon Pro Vega 56/64 (Vega10, "R7500") sections (see Add-Vega12).
$PolarisLines = @(
    'HKR,,"DalLogMask_Display Connectivity",%REG_BINARY%,0'
    'HKR,,DalDPSkipPowerOff,%REG_DWORD%,1'
    'HKR,,DalFeatureBacklightControl,%REG_DWORD%,0'
    'HKR,,DALOPTION_MinResBCD,%REG_BINARY%,00,00,00,00,00,00,00,60'
    'HKR,,DalPSRFeatureEnable,%REG_DWORD%,0'
    'HKR,,DalSupportCASOLinearScanout,%REG_DWORD%,1'
    'HKR,,DalVSRInitiallyDefaultToOff,%REG_DWORD%,1'
    'HKR,,DisableWorkstation,%REG_DWORD%,1'
    'HKR,,KMD_BootCampPlatform,%REG_DWORD%,1'
    'HKR,,KMD_EnableBrightnessInterface2,%REG_DWORD%,0'
    'HKR,,PP_Apple_Bootcamp_Enable,%REG_DWORD%,1'
    'HKR,,PP_EnableLoadFalconSmcFirmware,%REG_DWORD%,1'
    'HKR,,PP_Falcon_QuickTransition_Enable,%REG_DWORD%,1'
    'HKR,,PP_VariBrightFeatureEnable,%REG_DWORD%,0'
    # read only by the Polaris code (the Vega tables have no such entry), harmless for Vega
    'HKR,,PP_DisableFFC,%REG_DWORD%,1'
)
$PolarisVega = @{
    MfgSection = 'ATI.Mfg.NTamd64.10.0.1..19044'
    AddVega12 = $true
    Devices = @(
            @{ N = 'Radeon Pro 580'; S = 'ati2mtag_Polaris10'; H = 'PCI\VEN_1002&DEV_67DF&SUBSYS_0161106B&REV_C0'; V = '38,4C,05,66' }
            @{ N = 'Radeon Pro 575'; S = 'ati2mtag_Polaris10'; H = 'PCI\VEN_1002&DEV_67DF&SUBSYS_0162106B&REV_C4'; V = '38,5F,05,6A' }
            @{ N = 'Radeon Pro 570'; S = 'ati2mtag_Polaris10'; H = 'PCI\VEN_1002&DEV_67DF&SUBSYS_0163106B&REV_C5'; V = '38,46,05,65' }
            @{ N = 'Radeon Pro 580X'; S = 'ati2mtag_Polaris10'; H = 'PCI\VEN_1002&DEV_67DF&SUBSYS_0195106B&REV_C0'; V = '3E,6C,05,BE' }
            @{ N = 'Radeon Pro 575X'; S = 'ati2mtag_Polaris10'; H = 'PCI\VEN_1002&DEV_67DF&SUBSYS_019D106B&REV_C4'; V = '3E,83,05,C2' }
            @{ N = 'Radeon Pro 570X'; S = 'ati2mtag_Polaris10'; H = 'PCI\VEN_1002&DEV_67DF&SUBSYS_019E106B&REV_C5'; V = '3E,65,05,BD' }
            @{ N = 'AMD Radeon Pro 460'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_0160106B&REV_C0'; V = '4B,D4,06,55' }
            @{ N = 'AMD Radeon Pro 455'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_0166106B&REV_C7'; V = '4B,E7,06,59' }
            @{ N = 'AMD Radeon Pro 450'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_0167106B&REV_EF'; V = '4B,CE,06,54' }
            @{ N = 'Radeon Pro 560'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_016A106B&REV_C0'; V = '38,40,05,64' }
            @{ N = 'Radeon Pro 555'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_016B106B&REV_C7'; V = '38,53,05,68' }
            @{ N = 'Radeon Pro 550'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_016C106B&REV_EF'; V = '38,3A,05,63' }
            @{ N = 'Radeon Pro 550'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_0177106B&REV_EF'; V = '38,3A,05,63' }
            @{ N = 'Radeon Pro 560'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_0179106B&REV_C0'; V = '38,40,05,64' }
            @{ N = 'Radeon Pro 555'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_017A106B&REV_C7'; V = '38,53,05,68' }
            @{ N = 'Radeon Pro 560X'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_018F106B&REV_C2'; V = '3E,5E,05,BC' }
            @{ N = 'Radeon Pro 555X'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_0190106B&REV_E3'; V = '3E,75,05,C0' }
            @{ N = 'Radeon Pro 560X'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_0197106B&REV_C2'; V = '3E,5E,05,BC' }
            @{ N = 'Radeon Pro 555X'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67EF&SUBSYS_019F106B&REV_E3'; V = '3E,75,05,C0' }
            @{ N = 'Radeon Pro 565'; S = 'ati2mtag_Polaris11'; H = 'PCI\VEN_1002&DEV_67FF&SUBSYS_0164106B&REV_C0'; V = '38,59,05,69' }
            @{ N = 'Radeon Pro Vega 64'; S = 'ati2mtag_R7500'; H = 'PCI\VEN_1002&DEV_6860&SUBSYS_017C106B&REV_00'; V = '55,38,06,D6' }
            @{ N = 'Radeon Pro Vega 56'; S = 'ati2mtag_R7500'; H = 'PCI\VEN_1002&DEV_6867&SUBSYS_017B106B&REV_00'; V = '55,3C,06,D7' }
            @{ N = 'Radeon Pro Vega 48'; S = 'ati2mtag_R7500'; H = 'PCI\VEN_1002&DEV_6869&SUBSYS_0196106B&REV_00'; V = '55,40,06,D8' }
            @{ N = 'Radeon Pro Vega 64X'; S = 'ati2mtag_R7500'; H = 'PCI\VEN_1002&DEV_686B&SUBSYS_0188106B&REV_00'; V = '5C,C8,07,2E' }
            @{ N = 'Radeon Pro Vega 20'; S = 'ati2mtag_Vega12'; H = 'PCI\VEN_1002&DEV_69AF&SUBSYS_0198106B&REV_C0'; V = '55,0C,06,CE' }
            @{ N = 'Radeon Pro Vega 20'; S = 'ati2mtag_Vega12'; H = 'PCI\VEN_1002&DEV_69AF&SUBSYS_019A106B&REV_C0'; V = '55,0C,06,CE' }
            @{ N = 'Radeon Pro Vega 16'; S = 'ati2mtag_Vega12'; H = 'PCI\VEN_1002&DEV_69AF&SUBSYS_019B106B&REV_C7'; V = '55,24,06,D3' }
            @{ N = 'Radeon Pro Vega 16'; S = 'ati2mtag_Vega12'; H = 'PCI\VEN_1002&DEV_69AF&SUBSYS_0200106B&REV_C7'; V = '55,24,06,D3' }
            @{ N = 'AMD Radeon Pro Vega II'; S = 'ati2mtag_Vega20'; H = 'PCI\VEN_1002&DEV_66A3&SUBSYS_0201106B&REV_00'; V = '6D,76,07,F0' }
            @{ N = 'AMD Radeon Pro Vega II Duo'; S = 'ati2mtag_Vega20'; H = 'PCI\VEN_1002&DEV_66A3&SUBSYS_0203106B&REV_00'; V = '91,03,09,38' }
            @{ N = 'AMD Radeon Pro 580X'; S = 'ati2mtag_Polaris10'; H = 'PCI\VEN_1002&DEV_67DF&SUBSYS_0206106B&REV_C0'; V = '52,F9,06,B0' }
    )
    AddRegBefore = 'DelReg = ati2mtag_RemoveDeviceSettings'
    RegSectionBefore = 'ati2mtag_RemoveDeviceSettings'
    # name, device sections that get "AddReg = <name>", lines
    RegSets = @(
        @{ Name = 'falcon_polaris_vega'; Targets = @('ati2mtag_Polaris10', 'ati2mtag_Polaris11', 'ati2mtag_R7500', 'ati2mtag_Vega12', 'ati2mtag_Vega20'); Lines = $PolarisLines }
    )
}

$SeriesConfig = @{}
# navi: every Navi card except the 5600M. Original kernel; amdgcf.dat is patched (the kernel
# verifies it at StartDevice).
$SeriesConfig['navi'] = $NaviCommon.Clone()
Set-SeriesDevices $SeriesConfig['navi'] @($NaviCommon.Devices | Where-Object { $_.H -notmatch 'DEV_7360&' })
$SeriesConfig['navi'].Title = 'Radeon Pro RDNA1 (5000 series) and RDNA2 (6000 series)'
$SeriesConfig['navi'].PatchAmdgcf = $true
$SeriesConfig['navi'].Kernel = $null
# navi_5600m: only the Radeon Pro 5600M. It needs the 22.6.1 kernel (older kernel, no amdgcf
# check). The kernel is shipped (xz) in the output folder and is staged into the base folder
# before the catalog is generated, because install-manually.cmd replaces amdkmdag.sys the same way.
# DriverVer in the .inf gets the kernel's version.
$SeriesConfig['navi_5600m'] = $NaviCommon.Clone()
Set-SeriesDevices $SeriesConfig['navi_5600m'] @($NaviCommon.Devices | Where-Object { $_.H -match 'DEV_7360&' })
$SeriesConfig['navi_5600m'].Title = 'Radeon Pro 5600M'
$SeriesConfig['navi_5600m'].PatchAmdgcf = $false
$SeriesConfig['navi_5600m'].Kernel = 'amdkmdag_30.0.21030.1003.sys.xz'
# navi_5600m_dcevm / navi_5600m_dcevm_bsm: EXPERIMENTAL test packages for the 5600M with the ORIGINAL
# (current AMD) kernel, to find out whether the white screen + working cursor seen with the new
# kernel goes away. Both set KMD_EnableDceVmSupport=1 in the .inf; _bsm additionally sets
# KMD_BackingStoreMgrEnabled=0 (the two keys the BC-160 project writes). The new kernel verifies
# amdgcf.dat, so it is patched (7360:41). Build them with -OutDir outside drivers\ (not shipped).
$SeriesConfig['navi_5600m_dcevm'] = $NaviCommon.Clone()
Set-SeriesDevices $SeriesConfig['navi_5600m_dcevm'] @($NaviCommon.Devices | Where-Object { $_.H -match 'DEV_7360&' })
$SeriesConfig['navi_5600m_dcevm'].Title = 'Radeon Pro 5600M (TEST: original kernel, DceVm)'
$SeriesConfig['navi_5600m_dcevm'].PatchAmdgcf = $true
$SeriesConfig['navi_5600m_dcevm'].Kernel = $null
$SeriesConfig['navi_5600m_dcevm'].RegLines = @($NaviCommon.RegLines) + @('HKR,,KMD_EnableDceVmSupport,%REG_DWORD%,1')
$SeriesConfig['navi_5600m_dcevm_bsm'] = $SeriesConfig['navi_5600m_dcevm'].Clone()
$SeriesConfig['navi_5600m_dcevm_bsm'].Title = 'Radeon Pro 5600M (TEST: original kernel, DceVm + BackingStoreMgr off)'
$SeriesConfig['navi_5600m_dcevm_bsm'].RegLines = @($SeriesConfig['navi_5600m_dcevm'].RegLines) + @('HKR,,KMD_BackingStoreMgrEnabled,%REG_DWORD%,0')
# polaris_vega: Radeon Pro 400/500 series (Polaris), Vega and Vega II. Original kernel, no amdgcf.dat
# in the AMD package for these GPUs.
$SeriesConfig['polaris_vega'] = $PolarisVega.Clone()
Set-SeriesDevices $SeriesConfig['polaris_vega'] @($PolarisVega.Devices)
$SeriesConfig['polaris_vega'].Title = 'Radeon Pro Polaris (400/500 series) and Vega'
$SeriesConfig['polaris_vega'].PatchAmdgcf = $false
$SeriesConfig['polaris_vega'].Kernel = $null
$Cfg = $SeriesConfig[$Series]


# ===========================================================================
# Series metadata (drivers\<series>\metadata.ini), read by the installers
# ===========================================================================
# Plain Key=Value lines (readable from cmd and PowerShell). Values that are not given on the
# command line are taken over from the existing file, so a rebuild needs no extra arguments.
function Read-Meta([string]$Path) {
    $m = [ordered]@{}
    if (Test-Path -LiteralPath $Path) {
        foreach ($l in [IO.File]::ReadAllLines($Path)) {
            if ($l -match '^\s*([A-Za-z]\w*)\s*=\s*(.*?)\s*$') { $m[$Matches[1]] = $Matches[2] }
        }
    }
    $m
}

function Write-Meta([string]$Dir, [string]$BaseFolder) {
    $path = Join-Path $Dir 'metadata.ini'
    $old = Read-Meta $path
    $pick = { param($new, $key) if ($new) { $new } elseif ($old.Contains($key)) { $old[$key] } else { '' } }
    $ver  = & $pick $AmdVersion   'AmdVersion'
    $rel  = & $pick $RelNotesUrl  'RelNotesUrl'
    $dl   = & $pick $DownloadUrl  'DownloadUrl'
    if (-not $ver) { Fail 'AMD version unknown: pass -AmdVersion (e.g. 26.12.1) the first time' }
    if (-not $rel) { Warn 'RelNotesUrl is empty (pass -RelNotesUrl)' }
    if (-not $dl)  { Warn 'DownloadUrl is empty (pass -DownloadUrl)' }
    $lines = @(
        '# Generated by dev\build-driver.ps1 - do not edit by hand.'
        "Series=$Series"
        "Title=$($Cfg.Title)"
        "AmdVersion=$ver"
        "InfName=$InfName"
        "BaseFolder=$BaseFolder"
        "RelNotesUrl=$rel"
        "DownloadUrl=$dl"
        "AmdGcf=$(if ($Cfg.PatchAmdgcf) { 'amdgcf.dat' })"
        "Kernel=$($Cfg.Kernel)"
        "RegistryDriverVersion=$(if ($Cfg.Kernel) { $OriginalDriverVersion })"
    )
    [IO.File]::WriteAllText($path, (($lines -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding $false))
    Ok "wrote $path"
}
# ===========================================================================
# .inf patching
# ===========================================================================
$Latin1 = [Text.Encoding]::GetEncoding(28591)   # byte-exact round trip

function Find-Section([System.Collections.Generic.List[string]]$L, [string]$Name) {
    $starts = @(for ($i = 0; $i -lt $L.Count; $i++) { if ($L[$i] -ceq "[$Name]") { $i } })
    if ($starts.Count -ne 1) { Fail "section [$Name]: expected exactly 1 occurrence, found $($starts.Count)" }
    $s = $starts[0]; $e = $L.Count
    for ($i = $s + 1; $i -lt $L.Count; $i++) { if ($L[$i].StartsWith('[')) { $e = $i; break } }
    return @($s, $e)
}

# Adds the Vega12 (Radeon Pro Vega 16/20) sections. AMD's .inf has none; Apple's Vega12 settings are
# AMD's Vega10 ("R7500") settings plus three firmware-loading keys, so the sections are clones of the
# R7500 ones placed right before the Vega20 ones (order: R7500, Vega12, Vega20):
#   - install section: AddReg ati2mtag_AI_SoftwareDeviceSettings instead of VEGA_ (as in Apple's .inf)
#   - _SoftwareDeviceSettings: without the per-card BD keys, plus the Vega12 firmware keys
function Add-Vega12([System.Collections.Generic.List[string]]$L) {
    $s, $e = Find-Section $L 'ati2mtag_R7500'
    $body = @($L[($s + 1)..($e - 1)] | ForEach-Object { $_ -replace 'ati2mtag_R7500', 'ati2mtag_Vega12' })
    $nVega = @($body | Where-Object { $_ -match '^AddReg\s*=\s*ati2mtag_VEGA_SoftwareDeviceSettings\s*$' }).Count
    if ($nVega -ne 1) { Fail "ati2mtag_R7500: expected one AddReg = ati2mtag_VEGA_SoftwareDeviceSettings, found $nVega" }
    $body = @($body | ForEach-Object { $_ -replace '^(AddReg\s*=\s*)ati2mtag_VEGA_SoftwareDeviceSettings', '$1ati2mtag_AI_SoftwareDeviceSettings' })
    $s20, $e20 = Find-Section $L 'ati2mtag_Vega20'
    $L.InsertRange($s20, [string[]](@('[ati2mtag_Vega12]') + $body))
    foreach ($suffix in '.Services', '.HW', '.Software', '.Components', '_PX', '.GeneralConfigData') {
        $s, $e = Find-Section $L "ati2mtag_R7500$suffix"
        $block = @("[ati2mtag_Vega12$suffix]") + @($L[($s + 1)..($e - 1)] | ForEach-Object { $_ -replace 'ati2mtag_R7500', 'ati2mtag_Vega12' })
        $s20, $e20 = Find-Section $L "ati2mtag_Vega20$suffix"
        $L.InsertRange($s20, [string[]]$block)
    }
    $s, $e = Find-Section $L 'ati2mtag_R7500_SoftwareDeviceSettings'
    $sds = @($L[($s + 1)..($e - 1)] | Where-Object { $_ -notmatch '^HKR,,BD[0-9A-F]{18}' })
    while ($sds.Count -gt 0 -and $sds[-1].Trim() -eq '') { $sds = @($sds[0..($sds.Count - 2)]) }
    $fw = @('HKR,,DisableCailLoadUcode,%REG_DWORD%,1', 'HKR,,EnableSecureMmFwLoading,%REG_DWORD%,1', 'HKR,,PP_EnableUploadFirmware,%REG_DWORD%,1')
    $s20, $e20 = Find-Section $L 'ati2mtag_Vega20_SoftwareDeviceSettings'
    $L.InsertRange($s20, [string[]](@('[ati2mtag_Vega12_SoftwareDeviceSettings]') + $sds + $fw + @('')))
}

function Convert-Inf([string]$Text, $Cfg, [string]$DriverVerVersion) {
    if ($Text -match ';;\s*falcon') { Fail 'the .inf already contains Falcon changes' }
    $L = New-Object 'System.Collections.Generic.List[string]'
    $L.AddRange([string[]]($Text -split "`r`n"))
    $report = [ordered]@{}

    # 0. Sections that the original .inf lacks (Radeon Pro Vega 16/20)
    if ($Cfg.ContainsKey('AddVega12') -and $Cfg.AddVega12) { Add-Vega12 $L; $report['Vega12 sections'] = 8 }
    $sets = if ($Cfg.ContainsKey('RegSets')) { $Cfg.RegSets } else {
        ,@{ Name = $Cfg.RegSection; Targets = @($Cfg.Devices | ForEach-Object { $_.S } | Select-Object -Unique); Lines = $Cfg.RegLines } }

    # 1. Falcon devices at the top of the manufacturer section
    $s, $e = Find-Section $L $Cfg.MfgSection
    $block = @(';; falcon') + @($Cfg.Devices | ForEach-Object { '"{0}" = {1}, {2}' -f $_.N, $_.S, $_.H }) + @(';; org')
    $L.InsertRange($s + 1, [string[]]$block)
    $report['devices'] = $Cfg.Devices.Count

    # 2. AddReg = <falcon section> in each device section (in the order of the sets)
    $sections = @($Cfg.Devices | ForEach-Object { $_.S } | Select-Object -Unique)
    foreach ($sec in $sections) {
        foreach ($set in @($sets | Where-Object { $_.Targets -contains $sec })) {
            $s, $e = Find-Section $L $sec
            $at = -1
            for ($i = $s + 1; $i -lt $e; $i++) { if ($L[$i] -ceq $Cfg.AddRegBefore) { $at = $i; break } }
            if ($at -lt 0) { Fail "section [$sec]: anchor '$($Cfg.AddRegBefore)' not found" }
            $L.Insert($at, "AddReg = $($set.Name)")
        }
    }
    $report['AddReg sections'] = $sections.Count

    # 3. Remove the ExcludeID lines of Apple cards (SUBSYS ...106B) so nothing blocks the install
    $n = $L.RemoveAll([Predicate[string]]{ param($x) $x -match '^ExcludeID\s*=.*SUBSYS_[0-9A-F]{4}106B' })
    $report['ExcludeID removed'] = $n

    # 4. Per-device settings at the end of the SoftwareDeviceSettings sections
    foreach ($sec in $Cfg.DeviceSettings.Keys) {
        $s, $e = Find-Section $L $sec
        $last = $e - 1
        while ($last -gt $s -and $L[$last].Trim() -eq '') { $last-- }
        $L.InsertRange($last + 1, [string[]]$Cfg.DeviceSettings[$sec])
    }
    $report['device settings'] = ($Cfg.DeviceSettings.Values | ForEach-Object { $_.Count } | Measure-Object -Sum).Sum

    # 5. The Falcon registry sections
    $s, $e = Find-Section $L $Cfg.RegSectionBefore
    $blocks = @(foreach ($set in $sets) { @("[$($set.Name)]") + $set.Lines + @('') })
    $L.InsertRange($s, [string[]]$blocks)
    $report['registry lines'] = ($sets | ForEach-Object { $_.Lines.Count } | Measure-Object -Sum).Sum

    # 6. DriverVer: keep the date, replace the version (series that ship a different kernel)
    if ($DriverVerVersion) {
        $idx = @(for ($i = 0; $i -lt $L.Count; $i++) { if ($L[$i] -match '^DriverVer\s*=') { $i } })
        if ($idx.Count -ne 1) { Fail "expected exactly 1 DriverVer line, found $($idx.Count)" }
        $new = $L[$idx[0]] -replace '^(DriverVer\s*=\s*[^,]+,\s*)\S+', ('${1}' + $DriverVerVersion)
        if ($new -ceq $L[$idx[0]]) { Warn 'DriverVer already has that version' }
        $L[$idx[0]] = $new
        $report['DriverVer'] = $new
    }

    return @{ Text = ($L -join "`r`n"); Report = $report }
}

# ===========================================================================
# Helpers
# ===========================================================================
function Invoke-Native([string]$Exe, [string[]]$Arguments) {
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $out = & $Exe @Arguments 2>&1 | ForEach-Object { "$_" }; $code = $LASTEXITCODE }
    finally { $ErrorActionPreference = $old }
    return [pscustomobject]@{ Code = $code; Output = @($out) }
}

function Get-WdkTool([string]$Exe, [string]$Arch) {
    $bin = 'C:\Program Files (x86)\Windows Kits\10\bin'
    if (Test-Path $bin) {
        $dirs = Get-ChildItem $bin -Directory | Where-Object { $_.Name -match '^\d+\.\d+\.\d+\.\d+$' } |
                Sort-Object { [version]$_.Name } -Descending
        foreach ($d in $dirs) { $p = Join-Path $d.FullName "$Arch\$Exe"; if (Test-Path $p) { return $p } }
    }
    $c = Get-Command $Exe -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    return $null
}

function Remove-Staging([string]$Dir) {
    if (-not (Test-Path $Dir)) { return }
    # junctions (only ever created directly under WT6A_INF) must be removed as links,
    # never recursed into - that would delete the real AMD package
    $g = Join-Path $Dir 'WT6A_INF'
    if (Test-Path $g) {
        Get-ChildItem $g -Directory -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } |
            ForEach-Object { cmd /c rmdir "`"$($_.FullName)`"" | Out-Null }
    }
    Remove-Item $Dir -Recurse -Force -ErrorAction SilentlyContinue
}


# ===========================================================================
# Inputs
# ===========================================================================
if (-not $InfOnly) {
    if (-not $AmdDir) { Fail '-AmdDir is required (or use -InfOnly with -OriginalInf)' }
    if (-not (Test-Path -LiteralPath $AmdDir)) { Fail "AmdDir not found: $AmdDir" }
    $AmdDir = (Resolve-Path -LiteralPath $AmdDir).ProviderPath
}
if (-not $OriginalInf) {
    if ($InfOnly) { Fail '-InfOnly needs -OriginalInf' }
    $infs = @(Get-ChildItem $AmdDir -Filter *.inf -File)
    if ($infs.Count -ne 1) { Fail "expected exactly 1 .inf in $AmdDir, found $($infs.Count) (use -OriginalInf)" }
    $OriginalInf = $infs[0].FullName
}
$OriginalInf = (Resolve-Path -LiteralPath $OriginalInf).ProviderPath
if (-not $InfName) { $InfName = [IO.Path]::GetFileNameWithoutExtension($OriginalInf) -replace '_original$', '' }

$xz = Join-Path $DevDir 'xz.exe'
$patchGcf = Join-Path $DevDir 'patch-amdgcf.ps1'
foreach ($p in @($xz, $patchGcf)) { if (-not (Test-Path $p)) { Fail "missing $p" } }

New-Item -ItemType Directory -Force $OutDir | Out-Null
$OutDir = (Resolve-Path -LiteralPath $OutDir).ProviderPath

Info "Series      : $Series"
Info "Original inf: $OriginalInf"
Info "Output      : $OutDir  ($InfName.inf / .cat)"

$Stage = Join-Path ([IO.Path]::GetTempPath()) ("falcon-build-{0}-{1}" -f $Series, (Get-Date -Format 'yyyyMMddHHmmss'))
$Work  = Join-Path $Stage 'work'
$G     = Join-Path $Stage 'WT6A_INF'
New-Item -ItemType Directory -Force $Work, $G | Out-Null

try {
    # =======================================================================
    # 1. Kernel (series that ship their own amdkmdag.sys)
    # =======================================================================
    $kernelSys = $null; $kernelVersion = $null; $kernelXz = $null
    if ($Cfg.Kernel) {
        # The kernel is a permanent part of drivers\<series> (not generated, reused by every release).
        $kernelXz = Join-Path $Root "drivers\$Series\$($Cfg.Kernel)"
        if (-not (Test-Path $kernelXz)) { Fail "kernel not found: $kernelXz" }
        Copy-Item $kernelXz (Join-Path $Work 'amdkmdag.sys.xz')
        $r = Invoke-Native $xz @('-d', '-k', '-f', (Join-Path $Work 'amdkmdag.sys.xz'))
        $kernelSys = Join-Path $Work 'amdkmdag.sys'
        if ($r.Code -ne 0 -or -not (Test-Path $kernelSys)) { Fail "xz -d failed: $($r.Output -join ' ')" }
        $vi = (Get-Item $kernelSys).VersionInfo
        $kernelVersion = '{0}.{1}.{2}.{3}' -f $vi.FileMajorPart, $vi.FileMinorPart, $vi.FileBuildPart, $vi.FilePrivatePart
        Ok "kernel: $($Cfg.Kernel) -> version $kernelVersion"
        if ($Cfg.Kernel -notlike "*$kernelVersion*") { Warn "kernel file name does not contain its version ($kernelVersion)" }
    }

    # =======================================================================
    # 2. Patch the .inf
    # =======================================================================
    $origText = $Latin1.GetString([IO.File]::ReadAllBytes($OriginalInf))
    $origVer = [regex]::Match($origText, '(?m)^DriverVer\s*=\s*[^,]+,\s*(\S+)')
    $OriginalDriverVersion = if ($origVer.Success) { $origVer.Groups[1].Value } else { $null }
    $res = Convert-Inf $origText $Cfg $kernelVersion
    $patchedBytes = $Latin1.GetBytes($res.Text)
    $relMatch = [regex]::Match($res.Text, 'ReleaseVersion\s*,\s*,\s*"([^"]+)"', 'IgnoreCase')
    if (-not $relMatch.Success) { Fail 'no ReleaseVersion line in the .inf' }
    $ReleaseVersion = $relMatch.Groups[1].Value
    $catMatch = [regex]::Match($res.Text, '(?im)^CatalogFile\s*=\s*(\S+)')
    $CatName = if ($catMatch.Success) { $catMatch.Groups[1].Value } else { "$InfName.cat" }
    if ($CatName -ne "$InfName.cat") { Warn "CatalogFile in the .inf is '$CatName' but -InfName gives '$InfName.cat'" }
    Ok ("inf patched: " + (($res.Report.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ', '))
    Info "ReleaseVersion: $ReleaseVersion"
    Info "Original driver version: $OriginalDriverVersion"

    if ($InfOnly) {
        $dst = Join-Path $OutDir "$InfName.inf"
        [IO.File]::WriteAllBytes($dst, $patchedBytes)
        Ok "wrote $dst"
        return
    }

    # =======================================================================
    # 3. Base folder, tools
    # =======================================================================
    $base = @(Get-ChildItem $AmdDir -Directory | Where-Object { $_.Name -match '^B\d+$' -and (Test-Path (Join-Path $_.FullName 'amdkmdag.sys')) })
    if ($base.Count -ne 1) { Fail "expected exactly 1 base folder (B0xxxxx with amdkmdag.sys) in $AmdDir, found $($base.Count)" }
    $BaseName = $base[0].Name
    Info "Base folder : $BaseName"

    if ($MetaOnly) {
        Write-Meta $OutDir $BaseName
        return
    }

    $inf2cat = Get-WdkTool 'Inf2Cat.exe' 'x86'
    $signtool = Get-WdkTool 'signtool.exe' 'x64'
    if (-not $inf2cat)  { Fail 'Inf2Cat.exe not found - run dev\install-sdk-wdk.cmd' }
    if (-not $signtool) { Fail 'signtool.exe not found - run dev\install-sdk-wdk.cmd' }
    if (-not $NoSign -and -not (Test-Path $PfxPath)) { Fail "certificate not found: $PfxPath" }
    Info "Inf2Cat     : $inf2cat"
    Info "SignTool    : $signtool"

    # patched .inf in the work folder (patch-amdgcf reads ReleaseVersion from it)
    $patchedInf = Join-Path $Work "$InfName.inf"
    [IO.File]::WriteAllBytes($patchedInf, $patchedBytes)

    # =======================================================================
    # 4. amdgcf.dat (only for series whose kernel verifies it)
    # =======================================================================
    $patchedDat = Join-Path $Work 'amdgcf.dat'
    if ($Cfg.PatchAmdgcf) {
        $baseDat = Join-Path $base[0].FullName 'amdgcf.dat'
        $ids = @($Cfg.Devices | ForEach-Object {
            if ($_.H -match 'DEV_([0-9A-F]{4})&SUBSYS_[0-9A-F]{8}&REV_([0-9A-F]{2})') { "DEV_$($Matches[1])&REV_$($Matches[2])" }
        } | Select-Object -Unique)
        $r = Invoke-Native 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $patchGcf,
            '-In', $baseDat, '-Out', $patchedDat, '-Inf', $patchedInf, '-Ids', ($ids -join ','))
        $r.Output | ForEach-Object { Write-Host "       $_" }
        if ($r.Code -ne 0) { Fail 'patch-amdgcf.ps1 failed' }
        $r = Invoke-Native 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $patchGcf,
            '-In', $patchedDat, '-Inf', $patchedInf, '-Check')
        if ($r.Code -ne 0) { Fail "amdgcf.dat checksum check failed: $($r.Output -join ' ')" }
        Ok "amdgcf.dat: $($r.Output -join ' ')"
    } else {
        Info 'amdgcf.dat is not patched for this series (kernel does not verify it)'
    }

    # =======================================================================
    # 5. Staging copy of the AMD package (AmdDir itself is never touched)
    # =======================================================================
    Info "Staging in $Stage"
    # Only the .inf and the base folder are staged. Inf2Cat processes every .inf below the folder, and
    # for the other AMD packages (amdafd, amdwin, ...) it fails to rewrite their ready-made catalogs,
    # which made it report "Unable to create the catalog" (exit -1) although ours was created.
    Copy-Item $base[0].FullName (Join-Path $G $BaseName) -Recurse
    if ($Cfg.PatchAmdgcf) { Copy-Item $patchedDat (Join-Path $G "$BaseName\amdgcf.dat") -Force }
    if ($kernelSys)       { Copy-Item $kernelSys  (Join-Path $G "$BaseName\amdkmdag.sys") -Force }
    Copy-Item $patchedInf (Join-Path $G "$InfName.inf") -Force

    # =======================================================================
    # 6. Catalog
    # =======================================================================
    Info 'Running Inf2Cat (takes a minute)...'
    $t0 = Get-Date
    $r = Invoke-Native $inf2cat @("/driver:$G", '/os:10_X64')
    $cat = Join-Path $G $CatName
    $created = (Test-Path $cat) -and ((Get-Item $cat).LastWriteTime -ge $t0.AddSeconds(-2))
    if (-not $created) { $r.Output | Select-Object -Last 15 | ForEach-Object { Write-Host "       $_" }; Fail 'Inf2Cat did not create the catalog' }
    if ($r.Code -ne 0) { Warn "Inf2Cat exit code $($r.Code) (the catalog exists; it is verified below)" }
    Ok ("catalog created: {0} ({1} bytes)" -f $CatName, (Get-Item $cat).Length)

    # =======================================================================
    # 7. Sign + verify
    # =======================================================================
    if ($NoSign) {
        Warn 'Skipping signing (-NoSign): catalog is unsigned and not verified'
    } else {
        $signArgs = @('sign', '/fd', 'SHA256', '/f', $PfxPath, '/p', $PfxPassword, '/tr', $TimestampUrl, '/td', 'SHA256', $cat)
        $r = Invoke-Native $signtool $signArgs
        if ($r.Code -ne 0) {
            Warn "timestamp server failed ($TimestampUrl), retrying with Sectigo"
            $signArgs[7] = 'http://timestamp.sectigo.com'
            $r = Invoke-Native $signtool $signArgs
        }
        if ($r.Code -ne 0) {
            Warn 'both timestamp servers failed, signing without timestamp'
            $r = Invoke-Native $signtool @('sign', '/fd', 'SHA256', '/f', $PfxPath, '/p', $PfxPassword, $cat)
            if ($r.Code -ne 0) { $r.Output | ForEach-Object { Write-Host "       $_" }; Fail 'signtool sign failed' }
        }
        Ok 'catalog signed'

        $r = Invoke-Native $signtool @('verify', '/pa', $cat)
        if ($r.Code -ne 0) { $r.Output | ForEach-Object { Write-Host "       $_" }; Fail 'signature verification failed (/pa)' }
        Ok 'signature verifies (/pa)'
        $members = @("$InfName.inf", "$BaseName\amdgcf.dat", "$BaseName\amdkmdag.sys")
        foreach ($m in $members) {
            $f = Join-Path $G $m
            if (-not (Test-Path $f)) {
                if ($m -like '*amdgcf.dat' -and -not $Cfg.PatchAmdgcf) { continue }   # series without amdgcf.dat (e.g. polaris_vega)
                Warn "not checked (missing): $m"; continue
            }
            $r = Invoke-Native $signtool @('verify', '/pa', '/c', $cat, $f)
            if ($r.Code -ne 0) { $r.Output | ForEach-Object { Write-Host "       $_" }; Fail "catalog does not cover $m" }
            Ok "catalog covers $m"
        }
    }

    # =======================================================================
    # 8. Output (replace the previous version)
    # =======================================================================
    $keep = @("$InfName.inf", "$InfName.cat", "$InfName`_original.inf")
    if ($Cfg.PatchAmdgcf) { $keep += 'amdgcf.dat' }
    Get-ChildItem $OutDir -File | Where-Object { $_.Name -match '\.(inf|cat)$' -or $_.Name -in @('amdgcf.dat', 'amdgcf.dat.xz') } |
        Where-Object { $keep -notcontains $_.Name } |
        ForEach-Object { Info "removing previous: $($_.Name)"; Remove-Item $_.FullName -Force }

    [IO.File]::WriteAllBytes((Join-Path $OutDir "$InfName.inf"), $patchedBytes)
    Copy-Item $cat (Join-Path $OutDir "$InfName.cat") -Force
    if ($Cfg.PatchAmdgcf) { Copy-Item $patchedDat (Join-Path $OutDir 'amdgcf.dat') -Force }
    if ($kernelXz -and -not (Test-Path (Join-Path $OutDir $Cfg.Kernel))) { Copy-Item $kernelXz (Join-Path $OutDir $Cfg.Kernel) }
    $origCopy = Join-Path $OutDir "$InfName`_original.inf"
    if (-not (Test-Path $origCopy)) { Copy-Item $OriginalInf $origCopy }
    Write-Meta $OutDir $BaseName
    Ok "results in $OutDir"
    Get-ChildItem $OutDir -File | ForEach-Object { Write-Host ("       {0,-40} {1,12:N0}" -f $_.Name, $_.Length) }

    Write-Host ''
    Write-Host 'The installers read metadata.ini (base folder, driver version, links) - nothing to edit by hand.'
    Write-Host 'Then test the install.'
}
finally {
    if ($KeepStaging) { Info "Staging kept: $Stage" } else { Remove-Staging $Stage }
}
