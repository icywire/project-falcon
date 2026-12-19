<#
.SYNOPSIS
    Decodes / encodes AMD driver .inf obfuscated device keys (BD + 18 hex chars).

.DESCRIPTION
    AMD's .inf files name per-device registry values in [*_SoftwareDeviceSettings] sections
    with a 10-byte obfuscated PCI hardware ID, e.g. BDFDED8CEFEF94EFFDFF.

      byte 0  BD (magic)
      byte 1  ~SSID hi       byte 6  ~SVID lo
      byte 2  ~SSID lo       byte 7  ~SVID hi
      byte 3  ~DEV hi        byte 8  ~VEN lo 
      byte 4  ~DEV lo        byte 9  ~REV
      byte 5  ~VEN hi        (~ = XOR 0xFF)

    SUBSYS in a hardware ID is SSID followed by SVID (e.g. SUBSYS_0212106B = SSID 0212, SVID 106B).

.EXAMPLE
    dev\decode-pci-key.ps1 BDFDED8CEFEF94EFFDFF
    # PCI\VEN_1002&DEV_7310&SUBSYS_0212106B&REV_00

.EXAMPLE
    dev\decode-pci-key.ps1 -Encode 'PCI\VEN_1002&DEV_7360&SUBSYS_021E106B&REV_41'
    # BDFDE18C9FEF94EFFDBE

.EXAMPLE
    # Decode every BD... key in an .inf, with the section it lives in
    dev\decode-pci-key.ps1 -Inf drivers\navi\u0206915.inf

.EXAMPLE
    # Only the keys added by Falcon (";; falcon" blocks)
    dev\decode-pci-key.ps1 -Inf drivers\navi\u0206915.inf -FalconOnly
#>
[CmdletBinding(DefaultParameterSetName = 'Decode')]
param(
    [Parameter(ParameterSetName = 'Decode', Position = 0, ValueFromRemainingArguments = $true)]
    [string[]]$Key,

    [Parameter(ParameterSetName = 'Encode', Mandatory)]
    [string[]]$Encode,

    [Parameter(ParameterSetName = 'Inf', Mandatory)]
    [string]$Inf,

    [Parameter(ParameterSetName = 'Inf')]
    [switch]$FalconOnly
)

$ErrorActionPreference = 'Stop'

function ConvertFrom-PciKey([string]$k) {
    $k = $k.Trim().TrimEnd(',')
    if ($k -notmatch '^BD[0-9A-Fa-f]{18}$') { return $null }
    $b = 0..9 | ForEach-Object { [Convert]::ToByte($k.Substring(2 * $_, 2), 16) }
    $x = $b | ForEach-Object { $_ -bxor 0xFF }
    $ven  = ($x[5] -shl 8) -bor $x[8]
    $dev  = ($x[3] -shl 8) -bor $x[4]
    $svid = ($x[7] -shl 8) -bor $x[6]
    $ssid = ($x[1] -shl 8) -bor $x[2]
    $rev  = $x[9]
    [pscustomobject]@{
        Key = $k.ToUpper(); HardwareId = ('PCI\VEN_{0:X4}&DEV_{1:X4}&SUBSYS_{2:X4}{3:X4}&REV_{4:X2}' -f $ven, $dev, $ssid, $svid, $rev)
        VEN = '{0:X4}' -f $ven; DEV = '{0:X4}' -f $dev; SSID = '{0:X4}' -f $ssid; SVID = '{0:X4}' -f $svid; REV = '{0:X2}' -f $rev
    }
}

function ConvertTo-PciKey([string]$hwid) {
    $m = [regex]::Match($hwid.Trim(), '^PCI\\VEN_([0-9A-Fa-f]{4})&DEV_([0-9A-Fa-f]{4})&SUBSYS_([0-9A-Fa-f]{4})([0-9A-Fa-f]{4})&REV_([0-9A-Fa-f]{2})$')
    if (-not $m.Success) { throw "not a full hardware ID (PCI\VEN_xxxx&DEV_xxxx&SUBSYS_xxxxxxxx&REV_xx): $hwid" }
    $ven  = [Convert]::ToInt32($m.Groups[1].Value, 16); $dev  = [Convert]::ToInt32($m.Groups[2].Value, 16)
    $ssid = [Convert]::ToInt32($m.Groups[3].Value, 16); $svid = [Convert]::ToInt32($m.Groups[4].Value, 16)
    $rev  = [Convert]::ToInt32($m.Groups[5].Value, 16)
    $raw = @(($ssid -shr 8), ($ssid -band 0xFF), ($dev -shr 8), ($dev -band 0xFF), ($ven -shr 8),
             ($svid -band 0xFF), ($svid -shr 8), ($ven -band 0xFF), $rev)
    'BD' + (($raw | ForEach-Object { '{0:X2}' -f ($_ -bxor 0xFF) }) -join '')
}

switch ($PSCmdlet.ParameterSetName) {
    'Encode' {
        foreach ($h in $Encode) { [pscustomobject]@{ HardwareId = $h; Key = (ConvertTo-PciKey $h) } }
    }
    'Inf' {
        $sec = ''; $falcon = $false
        foreach ($line in [IO.File]::ReadAllLines((Resolve-Path -LiteralPath $Inf).ProviderPath)) {
            if ($line -match '^\[(.+)\]\s*$') { $sec = $Matches[1]; $falcon = $false; continue }
            if ($line -match '^;;\s*falcon') { $falcon = $true; continue }
            if ($line.Trim() -eq '') { $falcon = $false }
            if ($line -match '^HKR,,(BD[0-9A-Fa-f]{18})\b') {
                if ($FalconOnly -and -not $falcon) { continue }
                $d = ConvertFrom-PciKey $Matches[1]
                if ($d) { [pscustomobject]@{ Section = $sec; Key = $d.Key; HardwareId = $d.HardwareId } }
            }
        }
    }
    default {
        if (-not $Key) { Get-Help $PSCommandPath -Examples; return }
        foreach ($k in $Key) {
            $d = ConvertFrom-PciKey $k
            if ($d) { $d } else { Write-Warning "not a valid BD... key (BD + 18 hex chars): $k" }
        }
    }
}
