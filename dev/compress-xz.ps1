<#
.SYNOPSIS
    Compresses a file with xz (LZMA2, -9e = maximum) using dev\xz.exe.

.DESCRIPTION
    The original file is kept. The output is <file>.xz next to it, or -Output.
    Typical use: packing a kernel (amdkmdag.sys) for the repo.

.EXAMPLE
    dev\compress-xz.ps1 -Path amdkmdag.sys -Output drivers\navi_5600m\amdkmdag_30.0.21030.1003.sys.xz
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)][string]$Path,
    [string]$Output
)

$ErrorActionPreference = 'Stop'
$xz = Join-Path $PSScriptRoot 'xz.exe'
if (-not (Test-Path $xz)) { throw "missing $xz" }
$src = (Resolve-Path -LiteralPath $Path).ProviderPath
if (-not $Output) { $Output = "$src.xz" }
$Output = if ([IO.Path]::IsPathRooted($Output)) { $Output } else { Join-Path (Get-Location).ProviderPath $Output }

# xz writes <file>.xz next to the input, so compress a copy in a temp folder and move the result.
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('xz-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $tmp | Out-Null
try {
    $name = [IO.Path]::GetFileName($src)
    Copy-Item -LiteralPath $src (Join-Path $tmp $name)
    & $xz -9e -k -f (Join-Path $tmp $name)
    if ($LASTEXITCODE -ne 0) { throw "xz failed (exit $LASTEXITCODE)" }
    Move-Item -LiteralPath (Join-Path $tmp "$name.xz") $Output -Force
} finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
$a = (Get-Item -LiteralPath $src).Length; $b = (Get-Item -LiteralPath $Output).Length
'{0} -> {1}: {2:N0} -> {3:N0} bytes ({4:P0})' -f $name, $Output, $a, $b, ($b / [math]::Max($a, 1))
