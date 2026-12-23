# Xiaomi Mi 6X (wayne) — mainline Linux port

Mainline Linux port for the Xiaomi Mi 6X (`wayne`, Qualcomm SDM660 /
Snapdragon 660). The Mi 6X shares its board design with the Xiaomi Mi A2
(`jasmine`), so the device tree includes the upstream `jasmine` DTS and adds
only model-specific differences.

> **Status:** Source patches, build automation, the generic postmarketOS
> rootfs builder and the runtime initramfs overlays (GPU environment and
> SDM660 audio UCM/WirePlumber configuration) are complete. `boot.img`,
> `vendor.img` and `userdata.img` are produced by the build scripts. The
> kernel, rootfs, CPU DVFS, Plasma Mobile session, speaker/headphones/mic
> audio, Wi-Fi/Bluetooth and cameras have been tested on a physical Xiaomi
> Mi 6X.

## Project layout

| Path | Description |
| --- | --- |
| `build.sh` | One-shot build: fetch source, apply patches, compile, package kernel/vendor images |
| `build-rootfs.sh` | Build generic postmarketOS v26.12 (Alpine 3.25) rootfs as `userdata.img` |
| `rootfs-files/` | Static files copied into the generic rootfs by `build-rootfs.sh` |
| `rootfs-fragments/` | Config snippets appended by `build-rootfs.sh` |
| `rootfs-templates/` | Templates rendered by `build-rootfs.sh` (`hosts`, `fstab`) |
| `keys/` | postmarketOS repository public key used by `build-rootfs.sh` |
| `initramfs/init` | Minimal initramfs entrypoint; loads ordered scripts from `initramfs/lib/` and `initramfs/parts/` |
| `initramfs/rootfs/` | Device rootfs overlay (Freedreno env, SDM660 ALSA UCM, WirePlumber config) copied into `/newroot` once on first boot |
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
6. `ASoC: codecs: msm8916-wcd-digital: retry mclk enable after ADSP boot`
   - The SDM660 ADSP audio protection domain can come up shortly before the
     AFE service accepts clock commands; retry the `-EINVAL` mclk enable
     briefly so the codec probe does not fail permanently at boot.
7. `media: wayne: add IMX376/IMX486 cameras and SDM660 CAMSS fixes`
   - Adds the Sony IMX376 and IMX486 V4L2 sensor drivers, DW9763/DW9768 VCM
     support, the SDM660 CAMSS ISPIF/VFE/CSIPHY fixes and the shared
     Jasmine/Wayne camera device tree (rear IMX376 + rear IMX486 + front
     IMX376, CCI buses, MCLK/reset GPIOs and camera regulators).
8. `cpufreq: qcom: add CPRh/OSM CPU DVFS for SDM660`
   - Backports the relevant v16 CPRh/OSM series: shared CPR helpers, the CPRh
     driver and SDM660 tables, the SMEM SoC version helper, `qcom-cpufreq-osm`,
     SDM660 CPU OPP tables, L2 SAWs, CPU OPP/CPRh/OSM links and CPU cooling
     maps.  Adapted to the 7.4 genpd `attach_dev` signature.  Both clusters
     now scale via `qcom-cpufreq-osm` (Silver 300–1843 MHz, Gold 300–2208 MHz
     on the tested unit) instead of staying at the bootloader frequency.
9. `ASoC: tas2557: no extra data offset in I2S mode`
   - The TAS2557 speaker amplifier read every sample one BCLK late, causing
     crackling/distortion at normal volume; use the I2S-aligned offset 0.
10. `arm64: configs: wayne: enable the Qualcomm CCI I2C controller`
   - Enables `CONFIG_I2C_QCOM_CCI`, required to instantiate the IMX376/IMX486
     sensors and DW9763/DW9768 VCMs on the CCI buses.
11. `ASoC: tas2557: fix ASI word length and DAC gain scale`
   - The driver forced ASI1/ASI2 to 32-bit I2S word length regardless of the
     PCM format; Primary MI2S carries 16-bit stereo at 48 kHz/1.536 MHz. It now
     derives the word length from the stream and reapplies it after the
     firmware reset. The Speaker Playback Volume TLV scale is also corrected
     to the TAS2557 datasheet's 0..15 dB range, and the UCM Speaker path sets
     the initial DAC gain to 15.
12. `firmware/qcom/sensors/sns.reg`
   - Sensor registry generated from the stock `sensor_def_qcomdev.conf` for
     `qcom_sns_reg` / Snapdragon Sensor Core (`qcom_smgr` IIO sensors),
     exposed as both `sns.reg` and `sns.reg-xiaomi,wayne`.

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
it as ext4. It is a generic postmarketOS rootfs (OpenRC, Plasma Mobile by
default; `PMOS_UI=console` builds the minimal console variant); kernel, DTB,
modules and firmware come from `boot.img` and `vendor.img`. Generic
hardware-support packages (`bluez`, `iio-sensor-proxy`, `modemmanager`,
`urfkill`, `polkit-elogind`, `alsa-utils`, `pipewire-pulse`, `libcamera`,
`libcamera-ipa`, `libcamera-tools`, `libcamera-gstreamer`,
`pipewire-spa-libcamera` and their OpenRC services) are installed and enabled
by default so the image is usable without post-install steps. The Plasma
Mobile image also includes `plasma-camera`, the standard
`postmarketos-ui-plasma-mobile-extras` and web app meta packages.

The default Plasma Mobile power policy disables automatic suspend, idle
dimming and display blanking, and disables automatic screen locking, because
suspend/resume and panel blanking are not yet reliable on this bring-up
kernel. `sleep-inhibitor` is also extended with an always-active `sleep`
inhibitor so an idle phone cannot suspend when no SSH session is open; a
polkit rule additionally denies logind suspend/hibernate requests and
NetworkManager Wi-Fi powersave is disabled for bring-up stability. Users can
override the Plasma defaults in their own `~/.config/powerdevilrc` and remove
the rule/inhibitor once suspend support is verified.

The rootfs remains generic: it ships a minimal `/etc/deviceinfo`
(`deviceinfo_arch="aarch64"`) so postmarketOS helpers such as zram swap work,
loads `fuse` at boot for `xdg-document-portal`, and disables the PolicyKit
D-Bus activation file so the OpenRC-supervised `polkitd` is the single
instance (otherwise a boot-time activation race makes the OpenRC service fail).
Per-user OpenRC services are enabled under `~/.config/rc/runlevels`: the
session D-Bus daemon and PipeWire/WirePlumber stack in `boot`, and the XDG
portals in `default`.  OpenRC's `pam_openrc` starts `user.user` on the tinydm
autologin session and imports `DBUS_SESSION_BUS_ADDRESS` into Plasma, so the
compositor reuses the same session bus and PipeWire stack.
`/etc/profile.d/50-openrc-user-dbus.sh` provides the same address as a fallback
for interactive shells.

Requirements on the host: root access, `qemu-aarch64` binfmt_misc, `mke2fs`,
`e2fsck`, `img2simg`/`simg2img` (`android-sdk-libsparse-utils`), `chroot`,
`curl`, `tar`. Build with:

```sh
sudo ./build-rootfs.sh
```

Optional environment variables:

- `PMOS_UI=plasma-mobile` — postmarketOS UI meta package suffix (`plasma-mobile` default, `console`, `phosh`, …)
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
- ramdisk: gzip cpio of the Alpine 3.25.1 minirootfs plus `/init`, BusyBox
  applet symlinks, `rmtfs`/`tqftpserv`/`qcom-diag` and `bluez-btmgmt`
  installed from the Alpine and postmarketOS package repositories with
  `apk.static`
- cmdline: `console=ttyMSM0,115200n8 console=tty0 cpuidle.off=1 consoleblank=0`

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
   `/vendor/lib/firmware` on `/lib/firmware`. It also creates
   `/dev/disk/by-partlabel` links and loads `rmtfs_mem`, `qcom_pd_mapper` and
   `qrtr-smd` so the radio helper services can run before the rootfs starts.
   The read-only `persist` partition is consulted for the factory WLAN and
   Bluetooth MAC addresses (with the little-endian `bt.mac`/`.bt_nv.bin`
   byte order converted to the canonical address).
3. Loads essential modules with BusyBox `modprobe` (`msm`,
   `panel-novatek-nt36672a`, `novatek-nvt-ts`, USB and remoteproc drivers
   when present).
4. Finds the `userdata` partition the same way, mounts it ext4 read-write on
   `/newroot` (falling back to read-only/auto), moves the `/vendor` mount to
   `/newroot/vendor`, bind-mounts `vendor` modules/firmware into
   `/newroot/lib/modules` and `/newroot/lib/firmware`, moves `/proc`, `/sys`
   and `/dev`, copies the helper binaries installed into the Alpine
   initramfs (`rmtfs`, `tqftpserv`, `diag-router`, `btmgmt`) to
   `/var/lib/wayne-radio` in the new root, starts `start-radio` chrooted to
   run them and bring up MSS so `ath10k`/WLAN works without rootfs services,
   waits for `wlan0` and programs its persist MAC before rootfs services
   start, installs the initramfs rootfs overlay on first boot only (the
   Freedreno Adreno 512 workaround `FD_MESA_DEBUG=noblit,inorder,gmem` in
   `/etc/profile.d/90-freedreno-wayne.sh`, which is also sourced by
   `tinydm-run-session` through `/etc/profile`, and the SDM660 ALSA UCM and
   WirePlumber configs; `/etc/wayne-rootfs-overlay.done` marks completion),
   then runs `switch_root /newroot /sbin/init` (with
   `/usr/lib/systemd/systemd` and `/bin/init` as fallbacks). `start-radio`
   also waits for rootfs udev to create `hci0` and sets its persistent
   Bluetooth MAC through `btmgmt`.
5. On any failure (missing `vendor`, missing/unmountable `userdata`, no init
   found) it prints a diagnostic and opens a rescue shell on `/dev/console`
   (display `tty0` / serial `ttyMSM0`), plus a passwordless root shell on
   USB ACM (`/dev/ttyGS0`, accessible as `/dev/ttyACM0` on the host).

## vendor.img contents

- Ext4 filesystem labelled `vendor`; minimum size is 512 MiB
  (`VENDOR_SIZE_MB`) or larger if the content requires it.
- `/lib/modules/7.4.0-rc7-wayne/`: all 890 kernel modules, uncompressed and
  installed with `INSTALL_MOD_STRIP=1`, plus `modules.dep`, `modules.alias`
  and related metadata. The `build`/`source` symlinks are removed.
- `/lib/firmware/` is populated from `FIRMWARE_DIR` (project `firmware/`
  directory by default), which contains the stock-device firmware files
  required at runtime (WCN3990, QCA, Adreno, Venus, WLAN configuration, and
  `qcom/sensors/sns.reg` plus its `sns.reg-xiaomi,wayne` symlink for the
  ADSP Sensor Manager).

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
  rescue shell. Flash all three images together (`boot`, `vendor`,
  `userdata`) so the kernel, initramfs, modules and rootfs match; older images
  without the suspend/display-blanking power policy could suspend or blank the
  panel and appear frozen after a few minutes idle.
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
| Wi-Fi | WCN3990 / `ath10k` SNOC | Firmware required; MAC from `persist` |
| Bluetooth | WCN3990 (`qcom,wcn3990-bt`) | Firmware required; setup kept persistent; MAC from `persist` |
| Cameras | Sony IMX376 (rear + front) and IMX486 (rear) via CAMSS | V4L2/libcamera; DW9763/8 autofocus VCMs |
| Modem | MSS remoteproc (`mba.mbn`, `modem.mdt`) | Firmware required |
| Sensors | ADSP SSC (`qcom_sns_reg` + `qcom_smgr` IIO) | `sns.reg` included; userspace proxy needed |
| Video | Venus | Firmware required |
| GPU | Adreno 512 | `a512_zap.mbn` required |
| Audio | PM660L codec, LPASS, TAS2557 amplifier | UCM + WirePlumber config injected by initramfs; speaker, earpiece, headphones and mic |
| Battery/charger | PM660 charger + fuel gauge, RRADC | 3010 mAh |
| Other | PM660 haptics, IR LED (`gpio-ir-tx`) | — |

**Not supported:** fingerprint reader; NFC is not present on this device.
Modem voice/data needs firmware and userspace components not included here.
Camera image quality is basic because no libcamera tuning files are included
yet for the IMX376/IMX486 sensors.

## Known limitations

- The baseline is the `sdm660-mainline` integration branch, not pure mainline.
- The initramfs contains no firmware; it comes from `vendor.img` when provided
  through `FIRMWARE_DIR`.
- Sensor registry and Bluetooth persistence were smoke-tested on-device.
  Cellular data/voice and call audio (`q6voice`/CS-Voice) still need matching
  userspace components; camera image quality is basic because no libcamera
  tuning files are included for the IMX376/IMX486 sensors.
- `cpuidle.off=1` is included in the kernel cmdline to avoid unstable PSCI
  idle states seen on Wayne hardware. Automatic suspend and display blanking
  are disabled in the default Plasma Mobile rootfs policy to avoid the idle
  freeze seen with the earlier images.
- Weak-signal Wi-Fi/MSS recovery behavior may vary with firmware and userspace.
- Adreno 512 / Freedreno rendering corruption is worked around with the
  persistent `FD_MESA_DEBUG=noblit,inorder,gmem` environment written by the
  initramfs; remove those files (or override the variable) if a later Mesa
  version fixes the underlying A5xx issue.
