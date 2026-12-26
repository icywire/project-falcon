<div align="center">

<img src="images/logo.png" width="140" alt="Project Falcon">

# Project Falcon

**A tool for installing official AMD GPU drivers on Intel Macs running Windows.**

It supports Navi/Polaris/Vega cards (Radeon 400/500 and 5000/6000 series),<br />
and delivers drivers as close as possible to original AMD drivers.

<img alt="Platform" src="https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D4?style=for-the-badge&labelColor=2B2B2B&logo=data:image/svg%2Bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI%2BPHBhdGggZmlsbD0iI2ZmZiIgZD0iTTEgMy41bDkuNS0xLjN2OS4ySDF6TTExLjYgMmwxMS40LTEuNnYxMUgxMS42ek0xIDEyLjZoOS41djkuMkwxIDIwLjV6TTExLjYgMTIuNkgyM3YxMWwtMTEuNC0xLjZ6Ii8%2BPC9zdmc%2B">
<img alt="License" src="https://img.shields.io/badge/license-MIT-2EA44F?style=for-the-badge&labelColor=2B2B2B">
<a href="https://discord.gg/JrUCrVhFqz"><img alt="Discord" src="https://img.shields.io/badge/Discord-join-5865F2?style=for-the-badge&logo=discord&logoColor=white&labelColor=2B2B2B"></a>

</div>

## Drivers

| GPU | Latest supported AMD driver |
|---|---|
| Radeon Pro RDNA1 (5000 series) and RDNA2 (6000 series) | [AMD 26.12.1](https://www.amd.com/en/resources/support-articles/release-notes/RN-RAD-WIN-26-12-1.html) |
| Radeon Pro 5600M | [AMD 26.12.1](https://www.amd.com/en/resources/support-articles/release-notes/RN-RAD-WIN-26-12-1.html) |
| Radeon Pro Polaris (400/500 series) and Vega | [AMD 26.12.1 Polaris/Vega](https://www.amd.com/en/resources/support-articles/release-notes/RN-RAD-WIN-26-12-1-POLARIS-VEGA.html) |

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

## Overclocking/undervolting mobile cards

See [OVERCLOCKING.md](OVERCLOCKING.md)

## Information
<details>
  <summary><b>How does it work?</b></summary>

  To install official AMD drivers on Macs, Falcon does two things:
  * removes the lock that prevents installation on GPUs used in Macs (`.inf` and `amdgcf.dat`),
  * adds registry keys that Macs need for better power and screen management (`.inf`).
</details>

<details>
  <summary><b>Driver modifications</b></summary>

  My goal is to provide drivers as close as possible to original AMD drivers. I'm not doing any modifications or optimisations, driver binaries remain untouched.
</details>

<details>
  <summary><b>For developers</b></summary>

  How the driver packages are built (patched `.inf`, `amdgcf.dat`, catalog signing) is described in [dev/README.md](dev/README.md).
</details>

<details>
  <summary><b>Security</b></summary>

  All scripts are open source, so anyone can see what is does. Driver binaries keep AMD's original signatures.
</details>

<details>
  <summary><b>AI usage</b></summary>

  First few public versions were made by hand fully (earlier I was building drivers for my own use).
  But it was time-consuming. AI helped me to prepare scripts for building driver packages in automated way. #no_ai_slop
</details>

<details>
  <summary><b>Why "Falcon" ?</b></summary>

  I found this name in the BIOS of my Radeon Pro 5500M, and it's cool :sunglasses:
</details>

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

## License

The scripts and documentation in this repository are released under the [MIT License](LICENSE).

This repository does not include the AMD driver package - you download it from AMD yourself, and it remains subject to the [AMD license](https://www.amd.com/en/legal/eula/amd-software-eula.html).
