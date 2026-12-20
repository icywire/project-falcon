# test-5600m - experimental packages for the Radeon Pro 5600M with the ORIGINAL AMD kernel

Goal: find out whether the white screen with a moving mouse cursor, seen when the 5600M runs the new
AMD kernel (26.12.1, `32.0.21045.35002`), goes away with `KMD_EnableDceVmSupport=1`.
Everything needed is in this folder; `dev\` and `drivers\` are not used or changed.

| Variant | `.inf` registry additions (on top of the usual `falcon_navi` section) |
|---|---|
| `dcevm` | `KMD_EnableDceVmSupport=1` |
| `dcevm_bsm` | `KMD_EnableDceVmSupport=1` and `KMD_BackingStoreMgrEnabled=0` |

Note: AMD's own `.inf` sets `KMD_BackingStoreMgrEnabled=1`; the Falcon section is processed after it
(`AddReg = falcon_navi` comes last in the device section), so `dcevm_bsm` ends up with `0`.
Both variants: original signed `amdkmdag.sys` (26.12.1), `amdgcf.dat` with `7360:41` added and re-keyed to
the `.inf`'s `ReleaseVersion`, catalog signed with the Falcon certificate.

## Files

| File | Purpose |
|---|---|
| `build-all.ps1` | Builds both variants into `out\` (calls `build-driver.ps1`) |
| `build-driver.ps1` | Copy of `dev\build-driver.ps1` with the two test series; default output `out\<series>` |
| `patch-amdgcf.ps1`, `decode-pci-key.ps1`, `xz.exe`, `liblzma-5.dll` | Copies of the `dev\` helpers |
| `Project Falcon.pfx` / `.cer` | Falcon signing certificate (copies) |
| `u0206915_original.inf` | The unmodified AMD `.inf` of 26.12.1 (diff base) |
| `install-5600m-tests.cmd` | Installs one variant: menu `[1] dcevm` / `[2] dcevm + bsm`, or as an argument (own staging folder `stage\`, does not touch `C:\AMD`) |
| `uninstall-test.cmd` | Lists / removes (`/remove`) the test packages from the driver store |
| `out\navi_5600m_dcevm*\` | Built packages (`.inf`, `.cat`, `amdgcf.dat`, `metadata.ini`) |

## Use

Build (needs the unpacked AMD package and the SDK/WDK, see `dev\README.md`):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build-all.ps1
```

Install on the machine with the 5600M: run `install-5600m-tests.cmd` as Administrator (right click, *Run as
administrator*), pick `1` (dcevm) or `2` (dcevm + bsm) in the menu, restart, look at the result. The choice can also be
given as an argument (`install-5600m-tests.cmd 2`); `set DRYRUN=1` only prints the steps.

Check in `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\000N` (the key whose
`MatchingDeviceId` has `DEV_7360`): `KMD_EnableDceVmSupport = 1`, and for `dcevm_bsm` also `KMD_BackingStoreMgrEnabled = 0`.

If the screen is white: boot into Safe mode and run `uninstall-test.cmd /remove` (without `/remove` it only lists the packages), then install the normal Falcon
`navi_5600m` package. Test one variant at a time; remove the previous one first.

## Open points (from static analysis of the kernels, not tested on hardware)

- It is not known whether the kernel reads these options from the adapter key (what the `.inf` writes) or from the
  service key; the BC-160 project writes `KMD_EnableDceVmSupport` to both.
- The meaning of the flag bits that `KMD_EnableDceVmSupport` changes (`+0x44` bit `0x400` in 26.12.1) is not known.
