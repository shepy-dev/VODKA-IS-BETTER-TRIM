# VODKA IS BETTER — VRAM Trim

Unofficial fork of **VODKA v0.9.2** by **shepy-dev**.

**[Download the Windows installer → Releases](https://github.com/shepy-dev/VODKA-IS-BETTER-TRIM/releases)**

## What's added

- **VRAM Trim** is enabled by default when the DXGI memory budget is 10 GiB or less. Texture compaction uses a 20% fragmentation threshold. Fully empty GPU buffer heaps are eligible for release after 4 seconds of inactivity when less than 512 MiB remains below the memory target, or after 2 seconds when less than 256 MiB remains.
- **To disable Trim**, set `VODKA_VRAM_TRIM_8GB=0` before opening the launcher.
- **Memory diagnostics** are off by default. Set `LARP_MEM_LOG=1` before opening the launcher to log detailed memory statistics in `launcher.log`.

## Quick start

1. Download `VODKA-Setup.exe` and `VODKA-Setup.exe.sha256` from the same release.
2. Open PowerShell in the download folder and run `Get-FileHash .\VODKA-Setup.exe -Algorithm SHA256`. Compare the `Hash` value with the checksum in `VODKA-Setup.exe.sha256`. If they differ, do not run the installer.
3. Run `VODKA-Setup.exe` to install the fork. No administrator rights are required.
4. The first time you open the launcher, select the folder containing your copy of the game and click **Play**.

## License and credits

[GPL-3.0-or-later](LICENSE). Thanks to skuza and all VODKA and larp contributors for the work this fork builds on.
