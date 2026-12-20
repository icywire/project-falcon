<#
.SYNOPSIS
    Patch AMD's amdgcf.dat (add PCI device/revision pairs) and refresh its checksum.

.DESCRIPTION
    amdgcf.dat layout (little endian):
      u32  entry count
      u64  checksum, stored big endian
      count * 3 bytes: u16 (device id + 3*index + 12), u8 revision

    Entries must stay sorted by device id (the kernel stops searching at the first
    larger id). The checksum is a 64-bit hash (amdkmdag.sys, seed 0) of the entry
    table followed by the ASCII ReleaseVersion string from the driver's .inf
    (HKR,,ReleaseVersion,,"..."), so a table is only valid for one driver release.

.EXAMPLE
    # Patch: add the given IDs and re-key the table to that .inf's ReleaseVersion.
    # (The device list is supplied by the caller, e.g. dev\build-driver.ps1.)
    .\patch-amdgcf.ps1 -In a.dat -Out b.dat -Inf driver.inf -Ids 'DEV_7340&REV_40','DEV_7360&REV_41'

.EXAMPLE
    # Verify checksum of a file against a release (exit code 0 = OK, 1 = MISMATCH)
    .\patch-amdgcf.ps1 -In amdgcf.dat -Inf driver.inf -Check

.EXAMPLE
    # List entries / print the ReleaseVersion an .inf contributes
    .\patch-amdgcf.ps1 -In amdgcf.dat -List
    .\patch-amdgcf.ps1 -Inf driver.inf -PrintVersion
#>
[CmdletBinding()]
param(
    [string]$In,
    [string]$Out,
    [string]$Inf,
    [string]$ReleaseVersion,
    [string[]]$Ids = @(),
    [switch]$Check,
    [switch]$List,
    [switch]$PrintVersion
)

$ErrorActionPreference = 'Stop'

if (-not ('AmdGcf' -as [type])) {
Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Text;

public static class AmdGcf {
    const ulong K0 = 0xD6D018F5UL, K1 = 0xA2AA033BUL, C1 = 0x62992FC1UL, C2 = 0x30BC5B29UL;

    static ulong Ror(ulong x, int n) { return (x >> n) | (x << (64 - n)); }

    // 64-bit hash from amdkmdag.sys (seed 0), verified against real amdgcf.dat files.
    public static ulong Hash(byte[] d) {
        unchecked {
            ulong h = (0UL + C1) * K0;
            int n = d.Length, p = 0;
            if (n >= 32) {
                ulong a = h, b = h, c = h, e = h;
                while (p <= n - 32) {
                    ulong q0 = BitConverter.ToUInt64(d, p), q1 = BitConverter.ToUInt64(d, p + 8),
                          q2 = BitConverter.ToUInt64(d, p + 16), q3 = BitConverter.ToUInt64(d, p + 24);
                    p += 32;
                    a = Ror(a + q0 * K0, 29);
                    b = Ror(b + q1 * K1, 29);
                    a = a + c;
                    c = Ror(c + q2 * C1, 29);
                    b = b + e;
                    e = Ror(e + q3 * C2, 29);
                    c = c + a;
                    e = e + b;
                }
                ulong x = (Ror((a + e) * K0 + b, 37) * K1) ^ c;
                ulong y = (Ror((x + b) * K1 + a, 37) * K0) ^ e;
                ulong r8 = Ror((x + a) * K0 + y, 37) * K1;
                ulong rd = Ror((y + b) * K1 + x, 37) * K0;
                h = h + (rd ^ r8 ^ a ^ b);
            }
            if (n - p >= 16) {
                ulong u = BitConverter.ToUInt64(d, p), v = BitConverter.ToUInt64(d, p + 8);
                p += 16;
                ulong x = Ror(u * C1 + h, 29) * C2;
                ulong y = Ror(v * C1 + h, 29) * C2;
                ulong t = (Ror(x * K0, 21) + y) ^ x;
                t = (t + Ror(y * C2, 21)) ^ y;
                h = h + t;
            }
            if (n - p >= 8) { h = h + BitConverter.ToUInt64(d, p) * C2; p += 8; h ^= Ror(h, 55) * K1; }
            if (n - p >= 4) { h = h + (ulong)BitConverter.ToUInt32(d, p) * C2; p += 4; h ^= Ror(h, 26) * K1; }
            if (n - p >= 2) { h = h + (ulong)BitConverter.ToUInt16(d, p) * C2; p += 2; h ^= Ror(h, 48) * K1; }
            if (n - p >= 1) { h = h + (ulong)d[p] * C2; p += 1; h ^= Ror(h, 37) * K1; }
            h = Ror(h, 28) ^ h;
            h = h * K0;
            return Ror(h, 29) ^ h;
        }
    }

    // Returns entries as {deviceId, revision}.
    public static List<int[]> Parse(byte[] data) {
        if (data.Length < 12) throw new Exception("file too short for an amdgcf.dat");
        int count = BitConverter.ToInt32(data, 0);
        if (count < 0 || data.Length != 12 + 3 * count)
            throw new Exception("unexpected file size: header says " + count + " entries, file is " + data.Length + " bytes");
        List<int[]> l = new List<int[]>();
        for (int i = 0; i < count; i++) {
            int v = BitConverter.ToUInt16(data, 12 + 3 * i);
            l.Add(new int[] { (v - 3 * i - 12) & 0xFFFF, data[12 + 3 * i + 2] });
        }
        return l;
    }

    public static byte[] Build(List<int[]> entries, string releaseVersion) {
        byte[] table = new byte[entries.Count * 3];
        for (int i = 0; i < entries.Count; i++) {
            int v = (entries[i][0] + 3 * i + 12) & 0xFFFF;
            table[3 * i] = (byte)(v & 0xFF);
            table[3 * i + 1] = (byte)(v >> 8);
            table[3 * i + 2] = (byte)entries[i][1];
        }
        byte[] rv = Encoding.ASCII.GetBytes(releaseVersion);
        byte[] input = new byte[table.Length + rv.Length];
        Buffer.BlockCopy(table, 0, input, 0, table.Length);
        Buffer.BlockCopy(rv, 0, input, table.Length, rv.Length);
        ulong digest = Hash(input);
        byte[] result = new byte[12 + table.Length];
        Buffer.BlockCopy(BitConverter.GetBytes(entries.Count), 0, result, 0, 4);
        for (int i = 0; i < 8; i++) result[4 + i] = (byte)(digest >> (56 - 8 * i));
        Buffer.BlockCopy(table, 0, result, 12, table.Length);
        return result;
    }
}
"@
}

function Get-ReleaseVersion([string]$InfPath) {
    $m = [regex]::Match([IO.File]::ReadAllText($InfPath), 'ReleaseVersion\s*,\s*,\s*"([^"]+)"', 'IgnoreCase')
    if (-not $m.Success) { throw "no ReleaseVersion line found in $InfPath" }
    $m.Groups[1].Value
}

function Format-Entry($e) { 'DEV_{0:X4}&REV_{1:X2}' -f $e[0], $e[1] }
function Resolve-In([string]$p) { (Resolve-Path -LiteralPath $p).ProviderPath }

# ---------------------------------------------------------------------------

if ($PrintVersion) {
    if (-not $Inf) { throw '-PrintVersion needs -Inf' }
    Get-ReleaseVersion (Resolve-In $Inf)
    return
}

if (-not $In) { throw 'missing -In <amdgcf.dat>' }
$data = [IO.File]::ReadAllBytes((Resolve-In $In))
$entries = [AmdGcf]::Parse($data)

if ($List) {
    $entries | ForEach-Object { Format-Entry $_ }
    Write-Host "# $($entries.Count) entries"
    return
}

if (-not $ReleaseVersion) {
    if (-not $Inf) { throw 'need -Inf <driver.inf> or -ReleaseVersion <string>' }
    $ReleaseVersion = Get-ReleaseVersion (Resolve-In $Inf)
}

if ($Check) {
    $rebuilt = [AmdGcf]::Build($entries, $ReleaseVersion)
    $ok = [Convert]::ToBase64String($rebuilt) -eq [Convert]::ToBase64String($data)
    if ($ok) { Write-Host "OK ($($entries.Count) entries, ReleaseVersion=$ReleaseVersion)" }
    else {
        Write-Host 'MISMATCH'
        Write-Host ('  stored    : ' + (($data[4..11]    | ForEach-Object { $_.ToString('x2') }) -join ''))
        Write-Host ('  recomputed: ' + (($rebuilt[4..11] | ForEach-Object { $_.ToString('x2') }) -join ''))
    }
    if (-not $ok) { exit 1 }
    return
}

if (-not $Out) { throw 'missing -Out <patched amdgcf.dat>' }
$wanted = New-Object System.Collections.Generic.List[string]
# "powershell -File" passes 'A','B' as one string, so also split on commas/semicolons/spaces.
foreach ($item in $Ids) { foreach ($s in ($item -split '[,;\s]+')) { if ($s) { $wanted.Add($s) } } }

$have = @{}
foreach ($e in $entries) { $have[(Format-Entry $e)] = $true }
$added = 0
foreach ($s in $wanted) {
    $m = [regex]::Match($s.Trim(), '^DEV_([0-9A-Fa-f]{4})&REV_([0-9A-Fa-f]{2})$')
    if (-not $m.Success) { throw "bad id (expected DEV_xxxx&REV_yy): $s" }
    $key = 'DEV_{0}&REV_{1}' -f $m.Groups[1].Value.ToUpper(), $m.Groups[2].Value.ToUpper()
    if ($have.ContainsKey($key)) { Write-Host "already present: $key"; continue }
    $entries.Add([int[]]@([Convert]::ToInt32($m.Groups[1].Value, 16), [Convert]::ToInt32($m.Groups[2].Value, 16)))
    $have[$key] = $true; $added++
    Write-Host "added: $key"
}

$sorted = New-Object 'System.Collections.Generic.List[int[]]'
foreach ($e in ($entries | Sort-Object @{Expression = { $_[0] }}, @{Expression = { $_[1] }})) { $sorted.Add($e) }
$result = [AmdGcf]::Build($sorted, $ReleaseVersion)
$outPath = if ([IO.Path]::IsPathRooted($Out)) { $Out } else { Join-Path (Get-Location).ProviderPath $Out }
[IO.File]::WriteAllBytes($outPath, $result)
Write-Host ("wrote {0}: {1} entries ({2} added), ReleaseVersion={3}, checksum={4}" -f $outPath, $sorted.Count, $added, $ReleaseVersion, (($result[4..11] | ForEach-Object { $_.ToString('x2') }) -join ''))
