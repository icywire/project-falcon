<p align="center">
  <img src="images/logo.png" width="140" alt="Project Falcon">
</p>

<h1 align="center">Project Falcon</h1>

<p align="center">
  <b>A tool for installing official AMD GPU drivers on Intel Macs running Windows.</b><br>
  It supports Navi, Polaris and Vega cards, and delivers drivers as close as possible to original AMD drivers.
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D4?style=for-the-badge&labelColor=2B2B2B&logo=data:image/svg%2Bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI%2BPHBhdGggZmlsbD0iI2ZmZiIgZD0iTTEgMy41bDkuNS0xLjN2OS4ySDF6TTExLjYgMmwxMS40LTEuNnYxMUgxMS42ek0xIDEyLjZoOS41djkuMkwxIDIwLjV6TTExLjYgMTIuNkgyM3YxMWwtMTEuNC0xLjZ6Ii8%2BPC9zdmc%2B">
  <img alt="Macs" src="https://img.shields.io/badge/Macs-Intel-0071C5?style=for-the-badge&labelColor=2B2B2B&logo=intel&logoColor=white">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-2EA44F?style=for-the-badge&labelColor=2B2B2B">
  <a href="https://discord.gg/JrUCrVhFqz"><img alt="Discord" src="https://img.shields.io/badge/Discord-join-5865F2?style=for-the-badge&logo=discord&logoColor=white&labelColor=2B2B2B"></a>
</p>

## About

This project lets you install newer AMD GPU drivers on Macs with Navi, Polaris or Vega cards. Falcon only patches the official AMD driver (device list and a few registry settings) - the goal is to provide drivers as close as possible to the original ones.

Want to learn more and stay in touch? [<img src="images/discord.png" width="24" valign="middle"> Join our discord!](https://discord.gg/JrUCrVhFqz)

## Drivers

| GPU | Latest supported AMD driver |
|---|---|
| Radeon Pro RDNA1 (5000 series) and RDNA2 (6000 series) | [AMD 26.12.1](https://www.amd.com/en/resources/support-articles/release-notes/RN-RAD-WIN-26-12-1.html) |
| Radeon Pro 5600M* | [AMD 26.12.1](https://www.amd.com/en/resources/support-articles/release-notes/RN-RAD-WIN-26-12-1.html) |
| Radeon Pro Polaris (400/500 series) and Vega | [AMD 26.12.1 Polaris/Vega](https://www.amd.com/en/resources/support-articles/release-notes/RN-RAD-WIN-26-12-1-POLARIS-VEGA.html) |

\* Radeon Pro 5600M uses the 22.6.1 kernel.

Older driver versions are no longer shipped in this branch - they are available in the [`old_master`](https://github.com/icywire/project-falcon/tree/old_master) branch.

## Installation

1. Download this repository - click green "Code" button from top of this GitHub page, then "Download ZIP", and unzip it
2. Uninstall your existing GPU driver using DDU or RAPR (see [Tools](#tools) section below)
3. Download the official AMD driver matching your GPU (see [Drivers](#drivers) above)
4. Run official AMD driver installer you got in step 3. **Installation will fail** — that is expected — just close its window
5. In the extracted Falcon package, right-click `install-manually.cmd` and choose **Run as administrator**. **In case of any issues**, start it from a console:
   * click Option+R (or Win+R)
   * type `cmd` and hit Ctrl+Shift+Enter (to run as admin)
   * type `cd C:\Users\<your-username>\Downloads\project-falcon-master` and hit Enter
   * type `.\install-manually.cmd` and hit Enter
6. Script will show simple menu, where u need select an option that match your GPU
7. Patiently wait, sometime script hangs, just hit Enter after minute or so
8. To install AMD Software - run `C:\AMD\AMD-Software-Installer\Packages\Drivers\Display2\WT6A_INF\B...\ccc2_install.exe` (use `Display` if `Display2` doesn't work/exist)

## Safety

- The driver package is signed with the Project Falcon certificate (self-signed). The installer adds it to Windows' trusted certificates so that the patched driver can be installed.
- The installer is a plain batch script and the driver changes are plain text (`.inf`) - you can read both before running them.
- If something goes wrong, the previous Falcon version is available in the [`old_master`](https://github.com/icywire/project-falcon/tree/old_master) branch.

## Overclocking/undervolting mobile cards

See [OVERCLOCKING.md](OVERCLOCKING.md)

## For developers

How the driver packages are built (patched `.inf`, `amdgcf.dat`, catalog signing) is described in [dev/README.md](dev/README.md).

## Other

### Tools

#### Uninstalling drivers

[Display Driver Uninstaller (DDU)](https://www.guru3d.com/download/display-driver-uninstaller-download/) - recommended tool for cleanly uninstalling GPU drivers  
[DriverStoreExplorer (RAPR)](https://github.com/lostindark/DriverStoreExplorer) - browse and remove driver packages from the Windows Driver Store

#### Tuning

[MPO-GPU-FIX](https://github.com/RedDot-3ND7355/MPO-GPU-FIX) - small tool that might help fix stutters and improve FPS  

#### Overclocking tools

[MorePowerTool_1.3.19 (MPT)](tools/MorePowerTool_Setup-1.3.19.exe) - needed for overclocking/undervolting to change clocks/voltages/limits 
[restart64-gpu](tools/restart64-gpu.exe) - simple tool for hot-reloading AMD cards after using MPT or changing registry  

### Guides

VRM cooling mod for Macbooks - https://www.reddit.com/r/macbookpro/comments/gs6bal/2019_mbp_16_vrm_cooling_mod  
How to unlock Wattman settings using RadeonID with old 22.40 kernel - https://www.reddit.com/r/macgaming/comments/1c48skn/full_installation_guide_latest_2024_amd_2431

### Why "Falcon" ?
This names comes from BIOS dump of Radeon Pro 5500M, and also exists in driver registry (`PP_EnableLoadFalconSmcFirmware` and `PP_Falcon_QuickTransition_Enable` keys).
And it's cool, right? :sunglasses:

## License

The scripts and documentation in this repository are released under the [MIT License](LICENSE).

Files derived from AMD software (patched `.inf`, `amdgcf.dat`, the 22.6.1 kernel) remain subject to the [AMD Software End User License Agreement](https://www.amd.com/en/legal/eula/amd-software-eula.html). Tools by other authors (MorePowerTool, restart64-gpu, xz) remain under their own licenses.

Project Falcon is an independent project, not affiliated with or endorsed by AMD or Apple. It is provided as is, without any warranty - use it at your own risk.
