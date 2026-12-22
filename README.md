# Xiaomi Mi 6X (wayne) — mainline Linux port

Mainline Linux port for the Xiaomi Mi 6X (`wayne`, Qualcomm SDM660 /
Snapdragon 660). The Mi 6X shares its board design with the Xiaomi Mi A2
(`jasmine`), so the device tree includes the upstream `jasmine` DTS and adds
only model-specific differences.

> **Status:** Source patches, build automation and the generic postmarketOS
> rootfs builder are complete. `boot.img`, `vendor.img` and `userdata.img` are
> produced by the build scripts. The image set has been smoke-tested in this
> environment, not on a physical phone.

## Project layout

| Path | Description |
| --- | --- |
| `build.sh` | One-shot build: fetch source, apply patches, compile, package kernel/vendor images |
| `build-rootfs.sh` | Build generic postmarketOS v26.12 (Alpine 3.25) rootfs as `userdata.img` |
| `keys/` | postmarketOS repository public key used by `build-rootfs.sh` |
| `initramfs/init` | Initramfs init script (vendor mount, module loading, userdata handoff) |
| `mkbootimg.py` | Standalone Android boot image v0 writer/verifier (called by `build.sh`) |
| `patches/` | Wayne DTS/config/display/Bluetooth patches |
| `firmware/` | Device firmware (WCN3990, QCA, Adreno, Venus, WLAN config, sensor registry) embedded into `vendor.img` |
| `boot.img` | Kernel + DTB + Alpine minirootfs initramfs (project root) |
| `vendor.img` | Ext4 image with all stripped kernel modules and firmware |
| `userdata.img` | Ext4 postmarketOS rootfs, flashes to the `userdata` partition |
| `work/` | Downloads, extracted sources, build tree, staging, logs |

Device firmware lives in `firmware/` so the build is reproducible. Kernel
source, toolchain archives and the Alpine minirootfs are downloaded/cloned
into `work/`; `build.sh` keeps cached stamps so unchanged kernel source and
build trees are not rebuilt.

## Baseline

- Kernel tree: `sdm660-mainline/linux`, branch `sdm660-7.4-rc7`, commit
  `3bdf8f28c8d83fa58b0e2bab34a23e0b481da37f` (Linux 7.4-rc7 plus SDM660
  integration patches).
- Device tree baseline: `arch/arm64/boot/dts/qcom/sdm660-xiaomi-jasmine.dts`.
- Wayne differences were cross-checked against downstream Xiaomi SDM660
  `wayne`/`longcheer` DTS files and the community Wayne mainline port
  (`jakecommon/linux-sdm660-xiaomi-wayne`).
- Initramfs base: Alpine Linux minirootfs `3.25.1` (aarch64), verified by
  SHA-256 during download.

Pure mainline Linux 7.4 only contains a Redmi Note 7 (`lavender`) DTS for
SDM660; the Mi A2/Wayne display (Novatek NT36672A), touchscreen, audio
(PM660L codec + TAS2557), WCN3990 and GPU support lives in the
`sdm660-mainline` integration branch.

### Port changes

1. `arm64: dts: qcom: add Xiaomi Mi 6X (wayne)`
   - Adds `sdm660-xiaomi-wayne.dts`: includes `sdm660-xiaomi-jasmine.dts`,
     overrides model/compatible (`Xiaomi Mi 6X`, `xiaomi,wayne`), battery
     capacity (3010 mAh), sound card model and the second 3.3 V WCN3990 supply
     (`vdd-3.3-ch1-supply`).
   - Adds the DTB to `arch/arm64/boot/dts/qcom/Makefile` and documents
     `xiaomi,wayne` in `Documentation/devicetree/bindings/arm/qcom.yaml`.
2. `arm64: configs: add wayne_defconfig`
   - Defines `CONFIG_LOCALVERSION="-wayne"` and enables the SDM660 mainline
     peripheral set (based on `sdm660_defconfig`).
3. `arm64: configs: wayne: disable module compression`
   - Disables `CONFIG_MODULE_COMPRESS` so BusyBox `modprobe` in the initramfs
     can load uncompressed `.ko` modules directly from `vendor.img`.
4. `arm64: wayne: display/GPU bring-up fixes`
   - Enables DRM/MSM DPU/DSI and the NT36672A panel in the kernel, adjusts CMA
     and the WCN3990 supplies/dependencies.
5. `Bluetooth: hci_qca: keep WCN3990 set up across HCI open/close`
   - The WCN3990 supplies are shared with Wi-Fi on Wayne, so the power-off
     pulse does not reliably reset the controller. The setup is now done once
     and the controller stays running across HCI open/close, avoiding the
     second TLV download timeout when userspace sets the public address.
6. `firmware/qcom/sensors/sns.reg`
   - Sensor registry generated from the stock `sensor_def_qcomdev.conf` for
     `qcom_sns_reg` / Snapdragon Sensor Core (`qcom_smgr` IIO sensors).

## Build

Requirements on the host: `make`, host `gcc` (for host tools), `bison`,
`flex`, `bc`, `perl`, `python3`, `openssl`/`libssl-dev`, `libelf-dev`,
`pahole`, `dtc`, `patch`, `git`, `curl`, `cpio`, `gzip`, `mke2fs`,
`e2fsck`, `depmod` and Debian's `gcc-aarch64-linux-gnu`
(`aarch64-linux-gnu-gcc`). The kernel and cross tools are built with
`aarch64-linux-gnu-gcc`; host tools use host `gcc`.

```sh
./build.sh
```

Optional environment variables:

- `FORCE_REBUILD=1` — ignore cached source/build stamps and rebuild everything.
- `VENDOR_SIZE_MB=512` — minimum `vendor.img` size in MiB.
- `FIRMWARE_DIR=/path` — override the firmware directory copied into
  `/lib/firmware` inside `vendor.img` (default: `firmware/` in the project).
- `ALPINE_VERSION`, `ALPINE_BRANCH`, `ALPINE_SHA256` — override the pinned
  Alpine minirootfs input.

After a successful build, the project root contains `boot.img` and
`vendor.img`.

### postmarketOS rootfs (`userdata.img`)

The rootfs is built without `pmbootstrap`: `apk.static` installs Alpine 3.25
and postmarketOS v26.12 packages directly into a staging directory, then packs
it as ext4. It is a generic postmarketOS rootfs (OpenRC, console UI by
default); kernel, DTB, modules and firmware come from `boot.img` and
`vendor.img`.

Requirements on the host: root access, `qemu-aarch64` binfmt_misc, `mke2fs`,
`e2fsck`, `img2simg`/`simg2img` (`android-sdk-libsparse-utils`), `chroot`,
`curl`, `tar`. Build with:

```sh
sudo ./build-rootfs.sh
```

Optional environment variables:

- `PMOS_UI=console` — postmarketOS UI meta package suffix (`console`, `phosh`, …)
- `PMOS_USER=user`, `PMOS_PASSWORD=147147` — initial account credentials
- `PMOS_HOSTNAME=postmarketos` — image hostname
- `PMOS_EXTRA_PACKAGES` — space-separated extra packages
- `USERDATA_SIZE_MB=1024` — minimum image size (grows automatically if needed)
- `PMOS_CHANNEL=v26.12`, `PMOS_MIRROR`, `ALPINE_BRANCH`, `ALPINE_MIRROR`

The resulting `userdata.img` is an Android sparse ext4 image labelled
`userdata` (fastboot-compatible; use `simg2img` to inspect it locally). It grows
on first boot through the initramfs, has `sshd`/NetworkManager enabled and
password login for the created user (`sudo` is configured for that user). With
defaults the login is `user` / `147147`; change it through
`PMOS_USER`/`PMOS_PASSWORD` before flashing a shared image.

## boot.img format and initramfs

`boot.img` uses the SDM660/Android 8.1 boot header v0 layout:

- page size: 4096, base: `0x00000000`, kernel offset: `0x00008000`,
  ramdisk offset: `0x01000000`, tags offset: `0x00000100`
- kernel payload: `Image.gz` + `sdm660-xiaomi-wayne.dtb` (`Image.gz-dtb`)
- ramdisk: gzip cpio of the Alpine 3.25.1 minirootfs plus `/init` and
  BusyBox applet symlinks
- cmdline: `console=ttyMSM0,115200n8 console=tty0 cpuidle.off=1`

Initramfs `/init` flow (`initramfs/init`):

1. Mounts `devtmpfs` on `/dev`, `proc` on `/proc` and `sysfs` on `/sys`,
   runs `mdev -s` and sets `/proc/sys/kernel/hotplug` to `/sbin/mdev`.
   It also creates a USB ACM gadget through `configfs` (`/dev/ttyGS0`,
   shown as `/dev/ttyACM0` on a host PC) so console access works without a
   UART adapter; the kernel cmdline additionally registers `tty0` for the
   display console through simpledrm/fbcon. After a successful rootfs
   handoff, a root shell from the new root filesystem is started on
   `/dev/ttyGS0` as well. Boot progress and module errors are written to
   `/dev/kmsg`, so they appear in `dmesg`/`journalctl` output.
2. Finds the `vendor` partition via `/sys/class/block/*/uevent`
   (`PARTNAME=vendor`) with `/dev/disk/by-partlabel/vendor` as fallback,
   mounts it read-only on `/vendor`, then bind-mounts
   `/vendor/lib/modules` on `/lib/modules` and, when present,
   `/vendor/lib/firmware` on `/lib/firmware`.
3. Loads essential modules with BusyBox `modprobe` (`msm`,
   `panel-novatek-nt36672a`, `novatek-nvt-ts`, USB and remoteproc drivers
   when present).
4. Finds the `userdata` partition the same way, mounts it ext4 read-write on
   `/newroot` (falling back to read-only/auto), moves the `/vendor` mount to
   `/newroot/vendor`, bind-mounts `vendor` modules/firmware into
   `/newroot/lib/modules` and `/newroot/lib/firmware`, moves `/proc`, `/sys`
   and `/dev`, then runs `switch_root /newroot /sbin/init`
   (with `/usr/lib/systemd/systemd` and `/bin/init` as fallbacks).
5. On any failure (missing `vendor`, missing/unmountable `userdata`, no init
   found) it prints a diagnostic and opens a rescue shell on `/dev/console`
   (display `tty0` / serial `ttyMSM0`), plus a passwordless root shell on
   USB ACM (`/dev/ttyGS0`, accessible as `/dev/ttyACM0` on the host).

## vendor.img contents

- Ext4 filesystem labelled `vendor`; minimum size is 512 MiB
  (`VENDOR_SIZE_MB`) or larger if the content requires it.
- `/lib/modules/7.4.0-rc7-wayne/`: all 896 kernel modules, uncompressed and
  installed with `INSTALL_MOD_STRIP=1`, plus `modules.dep`, `modules.alias`
  and related metadata. The `build`/`source` symlinks are removed.
- `/lib/firmware/` is populated from `FIRMWARE_DIR` (project `firmware/`
  directory by default), which contains the stock-device firmware files
  required at runtime (WCN3990, QCA, Adreno, Venus, WLAN configuration, and
  `qcom/sensors/sns.reg` for the ADSP Sensor Manager).

**Device management (`devd`) recommendation:** the initramfs uses kernel
`devtmpfs` plus BusyBox `mdev` rather than a custom `devd` or udev. It is
small, needs no daemon, and covers coldplug (`mdev -s`) plus hotplug events.
Partition discovery is done independently by scanning `/sys` for
`PARTNAME=...`. After `switch_root`, the root filesystem's own init system
(systemd-udevd, eudev or mdev) takes over device management.

## Flashing and boot notes

- Unlock the bootloader before flashing. Never write `modem`, `persist`,
  `vendor` (unless intentionally replacing it), `recovery`, GPT or NV/EFS data
  without a backup.
- `fastboot flash boot boot.img` writes the kernel/DTB/initramfs image.
- `fastboot flash vendor vendor.img` **erases the stock vendor partition** and
  its firmware. Back it up first; the required firmware files (Wi-Fi WCN3990,
  modem, Adreno, Venus and audio firmware) are included in `vendor.img` from
  the project `firmware/` directory by default. Check the partition size with
  `fastboot getvar partition-size:vendor` before flashing; `vendor.img` must
  fit.
- `build-rootfs.sh` generates `userdata.img`; flash it with
  `fastboot flash userdata userdata.img` (this erases existing user data).
  The initramfs mounts `userdata`, grows the filesystem, and starts its init
  (OpenRC `/sbin/init` for the postmarketOS image); otherwise it drops to the
  rescue shell.
- The initramfs loads modules from `vendor.img`; the root filesystem can use
  the same modules through `/lib/modules` after `switch_root`.

## Enabled hardware (DTS)

| Hardware | Node / driver | Notes |
| --- | --- | --- |
| Debug UART | `blsp1_uart2` | `console=ttyMSM0,115200n8` |
| Keys | PM660L GPIO / PMIC PON | Volume up/down, power |
| Power | PM660 + PM660L SMD RPM regulators | — |
| Storage | `sdhc_1` (eMMC 5.1) | Built-in |
| USB | DWC3 + QUSB2 PHY | Peripheral mode |
| Display | Tianma `tl060fvxs16-00` + Novatek NT36672A | 1080x2160, WLED backlight |
| Touch | Novatek NT36672A (`novatek,nt36672a-ts`) | Panel follower |
| Wi-Fi | WCN3990 / `ath10k` SNOC | Firmware required |
| Bluetooth | WCN3990 (`qcom,wcn3990-bt`) | Firmware required; setup kept persistent across HCI open |
| Modem | MSS remoteproc (`mba.mbn`, `modem.mdt`) | Firmware required |
| Sensors | ADSP SSC (`qcom_sns_reg` + `qcom_smgr` IIO) | `sns.reg` included; userspace proxy needed |
| Video | Venus | Firmware required |
| GPU | Adreno 512 | `a512_zap.mbn` required |
| Audio | PM660L codec, LPASS, TAS2557 amplifier | UCM needed in userspace |
| Battery/charger | PM660 charger + fuel gauge, RRADC | 3010 mAh |
| Other | PM660 haptics, IR LED (`gpio-ir-tx`) | — |

**Not supported:** cameras and fingerprint reader; NFC is not present on this
device. Modem voice/data needs firmware and userspace components not included
here.

## Known limitations

- Not tested on a physical Mi 6X in this environment; DTB and hardware
  differences are based on the Mi A2 DTS and downstream/community Wayne ports.
- The baseline is the `sdm660-mainline` integration branch, not pure mainline.
- The initramfs contains no firmware; it comes from `vendor.img` when provided
  through `FIRMWARE_DIR`.
- Sensor registry and Bluetooth persistence fixes are built but require
  on-device validation; audio UCM and cellular data/voice need matching
  userspace configuration.
- `cpuidle.off=1` is included in the kernel cmdline to avoid unstable PSCI
  idle states seen on Wayne hardware.
- Weak-signal Wi-Fi/MSS recovery behavior may vary with firmware and userspace.
