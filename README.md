# lmde-pipa

Automated build scripts and GitHub Actions workflow for running **Debian 13 ("Trixie") ARM64 + Cinnamon + Linux Mint LMDE 7 ("Gigi") `arch:all` packages** on the **Xiaomi Pad 6** (`pipa` / Snapdragon 870).

> **Experimental Port:** Always back up your stock partitions and test `boot.img` with `./flash.sh --test-boot` before flashing permanently.

## What It Builds
- **Base OS:** Debian 13 (`trixie`) `arm64` via `debootstrap`
- **Desktop:** Cinnamon (`cinnamon-desktop-environment`, `nemo`, `lightdm`, `slick-greeter`, `onboard`)
- **Linux Mint additions:** Adds the LMDE 7 (`gigi`) APT repository with pinning so Debian stays authoritative for core libs while Mint's `arch:all` apps, themes, and icon packs install cleanly (`mint-themes`, `mint-y-icons`, `mintupdate`, `mintinstall`, etc.; any unavailable `amd64`-only package is skipped and logged in `out/missing-packages.txt`).
- **Kernel & firmware:** Reuses the matched `boot.img`, `/lib/modules`, `/lib/firmware`, and ALSA UCM2 files from `maakiopus/pipa-alarm` (rootfs ext4 labeled `arch_rootfs` to match `boot.img`'s cmdline).
- **Outputs:** `boot.img`, `lmde-pipa-rootfs.img.zst` (auto-split into `1900M` parts if >1.9 GiB), `merge-parts.sh`, `flash.sh`, `flash.cmd`, checksums, and package logs.

## Default Login
- **User / password:** `mint` / `mint` (`sudo` enabled — change password after first boot!)
- **Auto-login:** Enabled via LightDM into Cinnamon (`AUTO_LOGIN=1`).

## Flashing
```bash
# 1. Merge parts if split
./merge-parts.sh

# 2. Safe test boot first
./flash.sh --test-boot

# 3. Flash boot + rootfs (WIPES userdata unless you set ROOT_PART=linux)
./flash.sh
```
On Windows, use `flash.cmd test` and `flash.cmd` after decompressing `lmde-pipa-rootfs.img.zst` to `lmde-pipa-rootfs.img`.
