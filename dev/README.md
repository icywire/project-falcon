# dev - tools for building Falcon driver packages

Everything here is for maintainers. Users only need the repository root (`install-manually.cmd`) and `drivers\`.

| File | Purpose |
|---|---|
| `build-driver.ps1` | Main tool: official AMD package -> patched `.inf` + `amdgcf.dat` + signed `.cat` in `drivers\<series>` |
| `patch-amdgcf.ps1` | Add devices to `amdgcf.dat`, recompute/verify its checksum (called by `build-driver.ps1`) |
| `decode-pci-key.ps1` | Decode / encode the obfuscated `BD...` device keys of the `.inf` |
| `compress-xz.ps1` | Pack a file with `xz` (e.g. a kernel for the repo); uses `xz.exe` + `liblzma-5.dll` |
| `install-sdk-wdk.cmd` | Installs the Windows SDK + WDK with winget (`Inf2Cat.exe`, `signtool.exe`) |
| `Project Falcon.pfx` | Signing certificate (password `falcon`); the public part is `drivers\Project Falcon.cer` |

## Building a package for a new AMD release

1. Install the SDK/WDK once: `dev\install-sdk-wdk.cmd`.
2. Run the official AMD installer, let it unpack, close it (installation fails - expected). The package ends up in
   `C:\AMD\AMD-Software-Installer\Packages\Drivers\Display2\WT6A_INF` (Navi) or `...\Display\WT6A_INF` (Polaris/Vega).
   Each extraction can overwrite the other folder, so extract right before you build.
3. Copy the original `.inf` to `drivers\<series>\<name>_original.inf` (it is the diff base and is shipped in the repo).
4. Build (first time per release add `-AmdVersion`, `-RelNotesUrl`, `-DownloadUrl`; they are stored in `metadata.ini`):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File dev\build-driver.ps1 -Series navi `
    -AmdDir "C:\AMD\AMD-Software-Installer\Packages\Drivers\Display2\WT6A_INF" `
    -OriginalInf drivers\navi\u0206915_original.inf `
    -AmdVersion 26.12.1 -RelNotesUrl <url> -DownloadUrl <url>
```

5. Review the diff (`git diff --no-index drivers\<series>\*_original.inf drivers\<series>\*.inf`), then check the
   `[OK]` lines at the end: the signature verifies and the `.cat` covers the `.inf` and the files that are shipped/used
   (`amdgcf.dat`, `amdkmdag.sys`).

`build-driver.ps1` parameters: `-Series navi|navi_5600m|polaris_vega` (required), `-AmdDir`, `-OriginalInf`, `-OutDir`
(default `drivers\<series>`), `-InfName`, `-PfxPath`, `-PfxPassword`, `-TimestampUrl`, `-InfOnly` (write only the patched
`.inf`; needs `-OriginalInf`), `-NoSign`, `-MetaOnly` (rewrite only `metadata.ini`), `-KeepStaging`.
`metadata.ini` is what both installers read (base folder, driver version, links) - do not edit it by hand.

### What the generator does

- **Devices** are listed in the script (`$SeriesConfig`). It adds the Apple (`SUBSYS_....106B`) lines at the top of the
  device list (between `;; falcon` and `;; org`), removes **all** Apple `ExcludeID` lines (they would block the install),
  adds the `falcon_*` registry section (`AddReg` before `DelReg = ati2mtag_RemoveDeviceSettings`) and one
  `BD...` per-device key for each card at the end of its `<section>_SoftwareDeviceSettings`.
- **navi_5600m** is shipped separately: the old 22.6.1 kernel (`.sys.xz`, version 30.0.21030.1003) with the **original**
  AMD `amdgcf.dat` (that kernel does not verify it).
- **polaris_vega**: AMD's inf has no Vega12 family (Radeon Pro Vega 16/20, `DEV_69AF`), so the eight `ati2mtag_Vega12*`
  sections are cloned from the Vega10 (`R7500`) ones and placed right before the Vega20 ones. Apple's Vega12 settings are
  AMD's Vega10 settings plus three firmware-loading keys (`DisableCailLoadUcode`, `EnableSecureMmFwLoading`,
  `PP_EnableUploadFirmware`), which are added; the install section uses `ati2mtag_AI_SoftwareDeviceSettings` (as in Apple's
  .inf) instead of `VEGA_`.
- **Catalog**: Inf2Cat runs on a staging folder that contains *only* the patched `.inf` and the base folder
  (`B0xxxxx`). Do not put junctions/links to other AMD sub-packages there: Inf2Cat then tries to rewrite their ready-made
  `.cat` files and fails with "Unable to create the catalog" (exit -1) although our catalog is created.
  Staging is removed afterwards - never `Remove-Item -Recurse` on a folder that contains junctions (use `cmd /c rmdir`).
- **Signing**: `signtool sign /fd SHA256 /tr <timestamp> /td SHA256`; the timestamp server falls back from DigiCert to
  Sectigo, then to no timestamp. Verify with `signtool verify /pa <cat>` and `signtool verify /pa /c <cat> <file>`
  (a file is covered by the catalog if this succeeds). `/kp` fails for a self-signed certificate - that is expected.

## `BD...` device keys

`HKR,,BD..., %REG_BINARY%,...` lines in `*_SoftwareDeviceSettings` select the settings of one PCI device. The 20-hex-digit
name is 10 bytes, every byte except the first XOR 0xFF:

```
byte 0  BD (magic)
byte 1  ~SSID hi   byte 6  ~SVID lo
byte 2  ~SSID lo   byte 7  ~SVID hi
byte 3  ~DEV hi    byte 8  ~VEN lo
byte 4  ~DEV lo    byte 9  ~REV
byte 5  ~VEN hi
```

`SUBSYS_0212106B` = SSID `0212`, SVID `106B`. Bytes 1 and 8 are *not* in the order one would guess (this only shows with
SSIDs other than `02xx`, i.e. Polaris/Vega). Use `decode-pci-key.ps1`:

```powershell
dev\decode-pci-key.ps1 BDFDED8CEFEF94EFFDFF               # -> PCI\VEN_1002&DEV_7310&SUBSYS_0212106B&REV_00
dev\decode-pci-key.ps1 -Encode 'PCI\VEN_1002&DEV_7360&SUBSYS_021E106B&REV_41'
dev\decode-pci-key.ps1 -Inf drivers\navi\u0206915.inf -FalconOnly
```

## `amdgcf.dat`

Only the Navi package needs it (newer kernels verify it in `DISPATCHER::StartDevice`; on a mismatch the driver logs
"AMDGCF verification failed" and the device does not start). The Polaris/Vega package has none; the 5600M uses AMD's
original with the 22.6.1 kernel.

Layout (little endian): `u32 count`, `u64 checksum` (stored **big endian**), then `count * 3` bytes: `u16 (device id + 3*index + 12)`,
`u8 revision`. Entries must stay sorted by device id (the kernel stops at the first larger id).

The checksum is a 64-bit hash (seed 0) of `file[0xC:] + ReleaseVersion` (ASCII, no NUL), where `ReleaseVersion` is the
`HKR,,ReleaseVersion,,"..."` string of the driver's `.inf`. That ties a table to one release: identical tables still get
different checksums. The hash is AMD's own 4-accumulator, 32-byte-stripe routine (xxHash-like, not a public algorithm);
constants `K0=0xD6D018F5 K1=0xA2AA033B C1=0x62992FC1 C2=0x30BC5B29`; rotates 29 (main loop), 37 (merge), 29/21 (16-byte
tail), 55/26/48/37 (8/4/2/1-byte tails), 28 then 29 (final avalanche). `patch-amdgcf.ps1` implements it; it was confirmed
bit-exact against the real machine code (CPU emulation) and against the stored checksums of two real releases. If a
future build changes it, re-derive it the same way: disassemble the function called by the "AMDGCF verification failed"
path, translate it, and check against that build's own `amdgcf.dat` + `.inf`.

```powershell
dev\patch-amdgcf.ps1 -In amdgcf.dat -Inf driver.inf -Check        # exit 0 = checksum OK
dev\patch-amdgcf.ps1 -In amdgcf.dat -List
dev\patch-amdgcf.ps1 -Inf driver.inf -PrintVersion
dev\patch-amdgcf.ps1 -In a.dat -Out b.dat -Inf driver.inf -Ids 'DEV_7340&REV_40','DEV_7360&REV_41'
```
