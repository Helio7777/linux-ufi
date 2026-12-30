# linux-ufi

Custom ARM64 Linux kernel overlay, device tree, configuration, and automated Debian packaging for **Qualcomm MSM8916 UFI001C / UFI001B** Wi-Fi-only headless portable routers.

## Maintained Kernel Tracks

Both kernel tracks are built and released automatically from this single `main` branch via GitHub Actions:

| Track | Workflow | Upstream Target | Localversion |
| :--- | :--- | :--- | :--- |
| **LTS 6.18.y** | `.github/workflows/kernel-lts-6.18.yml` | Latest `6.18.x` LTS release on kernel.org | `-ufi-lts` |
| **Mainline** | `.github/workflows/kernel-mainline.yml` | Latest final upstream release (excludes `-rc`) | `-ufi-mainline` |

Historical full-tree branches (`ufi/linux-6.12.y`, `ufi/linux-7.2.y`, `ufi/linux-7.3.y`) and previous releases remain preserved for reference.

## Repository Layout

```text
├── configs/
│   └── ufi-base.config                                             # Base kernel config seed (resolved via olddefconfig)
├── dts/
│   └── msm8916-thwc-ufi001c-nomodem.dts                            # Wi-Fi-only DTS (modem & Venus disabled, ramoops enabled)
├── patches/
│   └── 0001-wifi-wcn36xx-guard-WCN3620-RX-survey-and-channel-metadata.patch
├── scripts/
│   ├── fetch-kernel.sh                                             # Resolves & downloads upstream kernel.org source
│   └── build-deb.sh                                                # Applies patches/DTS, tunes config, compiles & packages .deb
└── .github/workflows/
    ├── kernel-lts-6.18.yml                                         # Daily + push/PR/manual LTS 6.18 build & release
    └── kernel-mainline.yml                                         # Daily + push/PR/manual latest final release build & release
```

## Key Kernel Features

- **UFI001C Wi-Fi-only board support**: modem remoteproc/memory and Venus video codec disabled to reclaim RAM on 512 MiB devices; `ramoops` reserved at `0x9f600000` with `PSTORE_CONSOLE` and `MAGIC_SYSRQ`; USB peripheral mode with driverless **USB NCM**.
- **WCN3620 stability fix**: guards malformed RX survey/channel descriptors in `wcn36xx`.
- **Portable headless router stack**: built-in **TCP BBR + FQ**, dual-stack policy routing (`IP_MULTIPLE_TABLES`, `IPV6_MULTIPLE_TABLES`, `FIB_RULES`), **WireGuard**, **CAKE / IFB / ingress SQM**, **nftables flow offload**, and `SYN_COOKIES`.
- **Resource control & low-memory tuning**: **ZRAM** (LZO-RLE / LZ4), **PSI**, **CFS bandwidth (`CONFIG_CFS_BANDWIDTH` / cgroup v2 `cpu.max`)** for systemd `CPUQuota=`, Landlock + SLAB freelist hardening, and headless/debug bloat stripped.

## Installation (Debian on UFI001C)

Download the three `.deb` packages for either the **LTS 6.18** or **Mainline** release from GitHub Releases:

```bash
sudo dpkg -i --force-overwrite linux-image-*.deb linux-modules-*.deb ufi001c-dtb-*.deb
sudo sync-lkboot
sudo reboot
```

## Local Build

Install cross-build dependencies on Debian/Ubuntu (`gcc-aarch64-linux-gnu`, `binutils-aarch64-linux-gnu`, `bison`, `flex`, `libssl-dev`, `bc`, `kmod`, `libelf-dev`, `rsync`, `device-tree-compiler`, `patch`, `xz-utils`, `dpkg-dev`), then run:

```bash
# Example: build latest LTS 6.18.y (or pass "mainline")
eval "$(bash scripts/fetch-kernel.sh resolve lts-6.18)"
bash scripts/fetch-kernel.sh download "$target_tag" "$tarball_url" /tmp/linux-src
SRC=/tmp/linux-src LOCALVER=-ufi-lts bash scripts/build-deb.sh
```

Output `.deb` packages and `SHA256SUMS` are written to `dist/`.
