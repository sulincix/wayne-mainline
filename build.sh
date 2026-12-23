#!/usr/bin/env bash
# Build mainline Linux for Xiaomi Mi 6X (wayne) and package boot.img + vendor.img.
set -euo pipefail
export PATH="$PATH:/usr/sbin:/sbin"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$ROOT/work"
SRC="$WORK/source/linux-wayne"
BUILD="$WORK/build"
VENDOR_STAGE="$WORK/vendor-staging"
VENDOR_IMG="$ROOT/vendor.img"
BOOT_IMG="$ROOT/boot.img"
INITRAMFS_DIR="$WORK/initramfs"
INITRAMFS="$WORK/initramfs.cpio.gz"
DTB="$BUILD/arch/arm64/boot/dts/qcom/sdm660-xiaomi-wayne.dtb"
IMAGE_GZ="$BUILD/arch/arm64/boot/Image.gz"
IMAGE_GZ_DTB="$BUILD/Image.gz-dtb"

KERNEL_BRANCH="sdm660-7.4-rc7"
KERNEL_COMMIT="3bdf8f28c8d83fa58b0e2bab34a23e0b481da37f"
KERNEL_GIT="https://github.com/sdm660-mainline/linux.git"
CMDLINE="console=ttyMSM0,115200n8 console=tty0 cpuidle.off=1 consoleblank=0"

ALPINE_VERSION="${ALPINE_VERSION:-3.25.1}"
ALPINE_BRANCH="${ALPINE_BRANCH:-v3.25}"
ALPINE_URL="https://dl-cdn.alpinelinux.org/alpine/${ALPINE_BRANCH}/releases/aarch64/alpine-minirootfs-${ALPINE_VERSION}-aarch64.tar.gz"
ALPINE_TAR="$WORK/downloads/alpine-minirootfs-${ALPINE_VERSION}-aarch64.tar.gz"
ALPINE_SHA256="${ALPINE_SHA256:-ec3045bc27d4fdb0a6f4405f7f8a71058477832225c03f853f062e949d442964}"
APK_STATIC_VERSION="${APK_STATIC_VERSION:-3.0.14-r0}"
APK_STATIC_URL="https://dl-cdn.alpinelinux.org/alpine/${ALPINE_BRANCH}/main/x86_64/apk-tools-static-${APK_STATIC_VERSION}.apk"
APK_STATIC_TAR="$WORK/downloads/apk-tools-static-${APK_STATIC_VERSION}-x86_64.apk"
APK_STATIC_SHA256="${APK_STATIC_SHA256:-f5c79815ca3c559d4d10aa242282a59922f6c641a90006ecd9e1ae1593451db7}"
PMOS_REPO="${PMOS_REPO:-http://mirror.nura.eco/postmarketos/v26.12}"

VENDOR_SIZE_MB="${VENDOR_SIZE_MB:-512}"
FIRMWARE_DIR="${FIRMWARE_DIR:-$ROOT/firmware}"
FORCE_REBUILD="${FORCE_REBUILD:-0}"
HOSTCC="${HOSTCC:-gcc}"
APP_SYMLINKS="sh ash mount umount switch_root mdev modprobe sleep grep basename dirname mkdir cat ls dmesg reboot poweroff blkid findfs chroot ln setsid getty"

mkdir -p "$WORK/source" "$WORK/downloads" "$BUILD"
rm -rf "$WORK/debs" "$WORK/tmp" "$WORK/test.o"

if ! command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
	echo "error: aarch64-linux-gnu-gcc not found; install gcc-aarch64-linux-gnu" >&2
	exit 1
fi
CROSS_COMPILE="$(dirname "$(command -v aarch64-linux-gnu-gcc)")/aarch64-linux-gnu-"
if ! command -v rustc >/dev/null 2>&1 || ! command -v bindgen >/dev/null 2>&1; then
	echo "error: rustc/bindgen not found; install Debian packages rustc rust-src bindgen libclang-dev" >&2
	exit 1
fi
if ! command -v fakeroot >/dev/null 2>&1; then
	echo "error: fakeroot not found; install Debian package fakeroot" >&2
	exit 1
fi
RUST_LIB_SRC="${RUST_LIB_SRC:-$(ls -d /usr/src/rustc-*/library 2>/dev/null | sort -V | tail -n1)}"
if [[ ! -f "$RUST_LIB_SRC/core/src/lib.rs" ]]; then
	echo "error: Rust core library source not found at $RUST_LIB_SRC; install rust-src" >&2
	exit 1
fi
export RUST_LIB_SRC
STAMP="$(cat "$ROOT"/patches/*.patch | sha256sum | awk '{print $1}') $KERNEL_COMMIT"

build_make() {
	make -C "$SRC" O="$BUILD" ARCH=arm64 \
		CROSS_COMPILE="$CROSS_COMPILE" HOSTCC="$HOSTCC" "$@"
}

kernel_release() {
	make -s -C "$SRC" O="$BUILD" ARCH=arm64 \
		CROSS_COMPILE="$CROSS_COMPILE" kernelrelease
}

prepare_source() {
	if [[ -f "$SRC/.wayne-stamp" && "$(cat "$SRC/.wayne-stamp")" == "$STAMP" ]]; then
		echo "==> Kernel source up to date"
		return
	fi
	echo "==> Cloning kernel source (${KERNEL_BRANCH})"
	rm -rf "$SRC"
	git clone --depth 1 --branch "$KERNEL_BRANCH" --single-branch "$KERNEL_GIT" "$SRC"
	if [[ "$(git -C "$SRC" rev-parse HEAD)" != "$KERNEL_COMMIT" ]]; then
		git -C "$SRC" fetch --depth 1 origin "$KERNEL_COMMIT"
		git -C "$SRC" checkout -q "$KERNEL_COMMIT"
	fi
	rm -rf "$SRC/.git"
	echo "==> Applying wayne patches"
	for p in "$ROOT"/patches/*.patch; do
		echo "    $(basename "$p")"
		patch -d "$SRC" -p1 --batch --forward < "$p"
	done
	printf '%s\n' "$STAMP" > "$SRC/.wayne-stamp"
}

build_kernel() {
	if [[ "$FORCE_REBUILD" != 1 && -f "$BUILD/.wayne-stamp" &&
		"$(cat "$BUILD/.wayne-stamp")" == "$STAMP" &&
		-s "$IMAGE_GZ" && -s "$DTB" ]]; then
		echo "==> Kernel build up to date"
		return
	fi
	echo "==> Configuring and building kernel, dtbs and modules"
	rm -rf "$BUILD"
	mkdir -p "$BUILD"
	build_make wayne_defconfig
	build_make -j"$(nproc)" Image.gz dtbs modules
	printf '%s\n' "$STAMP" > "$BUILD/.wayne-stamp"
}

stage_modules() {
	local krel="$1"
	echo "==> Staging modules for vendor.img"
	rm -rf "$VENDOR_STAGE"
	mkdir -p "$VENDOR_STAGE"
	build_make INSTALL_MOD_PATH="$VENDOR_STAGE" INSTALL_MOD_STRIP=1 modules_install
	rm -f "$VENDOR_STAGE/lib/modules/$krel/build" "$VENDOR_STAGE/lib/modules/$krel/source"
	if [[ -n "$FIRMWARE_DIR" ]]; then
		if [[ ! -d "$FIRMWARE_DIR" ]]; then
			echo "error: FIRMWARE_DIR does not exist: $FIRMWARE_DIR" >&2
			exit 1
		fi
		echo "==> Copying firmware from $FIRMWARE_DIR"
		mkdir -p "$VENDOR_STAGE/lib/firmware"
		cp -a "$FIRMWARE_DIR"/. "$VENDOR_STAGE/lib/firmware/"
	fi
}

make_vendor_img() {
	local krel="$1" need_kb size_mb
	echo "==> Creating vendor.img"
	need_kb=$(du -sk "$VENDOR_STAGE" | awk '{print $1}')
	size_mb=$(( (need_kb + 1023) / 1024 + 128 ))
	if (( size_mb < VENDOR_SIZE_MB )); then
		size_mb="$VENDOR_SIZE_MB"
	fi
	rm -f "$VENDOR_IMG"
	truncate -s "${size_mb}M" "$VENDOR_IMG"
	fakeroot -- sh -c 'chown -R 0:0 "$1" && mke2fs -q -t ext4 -L vendor -d "$1" "$2"' sh "$VENDOR_STAGE" "$VENDOR_IMG"
	e2fsck -fn "$VENDOR_IMG" >/dev/null
	echo "    vendor.img: ${size_mb} MiB, kernel release ${krel}"
}

prepare_initramfs() {
	echo "==> Preparing Alpine minirootfs ${ALPINE_VERSION} for initramfs"
	if [[ ! -s "$ALPINE_TAR" ]] ||
		! printf '%s  %s\n' "$ALPINE_SHA256" "$ALPINE_TAR" | sha256sum -c - >/dev/null 2>&1; then
		rm -f "$ALPINE_TAR"
		curl -fL --retry 3 -o "$ALPINE_TAR.tmp" "$ALPINE_URL"
		mv "$ALPINE_TAR.tmp" "$ALPINE_TAR"
		printf '%s  %s\n' "$ALPINE_SHA256" "$ALPINE_TAR" | sha256sum -c -
	fi
	if [[ ! -s "$APK_STATIC_TAR" ]] ||
		! printf '%s  %s\n' "$APK_STATIC_SHA256" "$APK_STATIC_TAR" | sha256sum -c - >/dev/null 2>&1; then
		rm -f "$APK_STATIC_TAR"
		curl -fL --retry 3 -o "$APK_STATIC_TAR.tmp" "$APK_STATIC_URL"
		mv "$APK_STATIC_TAR.tmp" "$APK_STATIC_TAR"
		printf '%s  %s\n' "$APK_STATIC_SHA256" "$APK_STATIC_TAR" | sha256sum -c -
	fi
	rm -rf "$INITRAMFS_DIR"
	mkdir -p "$INITRAMFS_DIR"
	tar -xzf "$ALPINE_TAR" -C "$INITRAMFS_DIR"
	test -x "$INITRAMFS_DIR/bin/busybox"
	echo "==> Installing initramfs packages with apk"
	rm -rf "$WORK/apk-static"
	mkdir -p "$WORK/apk-static"
	tar -xzf "$APK_STATIC_TAR" -C "$WORK/apk-static" 2>/dev/null
	if [[ ! -x "$WORK/apk-static/sbin/apk.static" ]]; then
		echo "error: apk.static not found in $APK_STATIC_TAR" >&2
		exit 1
	fi
	mkdir -p "$INITRAMFS_DIR/etc/apk/keys"
	install -m 0644 "$ROOT/keys/build.postmarketos.org.rsa.pub" \
		"$INITRAMFS_DIR/etc/apk/keys/"
	if ! grep -qF "$PMOS_REPO" "$INITRAMFS_DIR/etc/apk/repositories"; then
		printf '%s\n' "$PMOS_REPO" >> "$INITRAMFS_DIR/etc/apk/repositories"
	fi
	"$WORK/apk-static/sbin/apk.static" --root "$INITRAMFS_DIR" --arch aarch64 \
		--no-cache --no-scripts add busybox e2fsprogs e2fsprogs-extra \
		rmtfs tqftpserv qcom-diag bluez-btmgmt
	test -x "$INITRAMFS_DIR/usr/sbin/resize2fs"
	test -x "$INITRAMFS_DIR/sbin/e2fsck"
	test -x "$INITRAMFS_DIR/usr/bin/rmtfs"
	test -x "$INITRAMFS_DIR/usr/bin/tqftpserv"
	test -x "$INITRAMFS_DIR/usr/bin/diag-router"
	test -x "$INITRAMFS_DIR/usr/bin/btmgmt"
	if [[ -e "$INITRAMFS_DIR/bin/bbsuid" ]]; then
		chmod 4755 "$INITRAMFS_DIR/bin/bbsuid"
	fi
	mkdir -p "$INITRAMFS_DIR"/{dev,proc,sys,newroot,vendor,lib/modules,lib/firmware}
	for app in $APP_SYMLINKS; do
		for dir in bin sbin; do
			ln -sf /bin/busybox "$INITRAMFS_DIR/$dir/$app"
		done
	done
	install -m 0755 "$ROOT/initramfs/init" "$INITRAMFS_DIR/init"
	install -m 0755 "$ROOT/initramfs/start-radio" "$INITRAMFS_DIR/usr/bin/wayne-radio-start"
	mkdir -p "$INITRAMFS_DIR/usr/share/wayne/init" \
		"$INITRAMFS_DIR/usr/share/wayne/rootfs"
	cp -a "$ROOT/initramfs/lib" "$INITRAMFS_DIR/usr/share/wayne/init/"
	cp -a "$ROOT/initramfs/parts" "$INITRAMFS_DIR/usr/share/wayne/init/"
	cp -a "$ROOT/initramfs/rootfs/." "$INITRAMFS_DIR/usr/share/wayne/rootfs/"
	( cd "$INITRAMFS_DIR" && find . -print0 |
		cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$INITRAMFS" )
}

make_boot_img() {
	echo "==> Creating Image.gz-dtb"
	cat "$IMAGE_GZ" "$DTB" > "$IMAGE_GZ_DTB"
	echo "==> Packaging Android boot image (header v0)"
	python3 "$ROOT/mkbootimg.py" \
		--kernel "$IMAGE_GZ_DTB" \
		--ramdisk "$INITRAMFS" \
		--cmdline "$CMDLINE" \
		--output "$BOOT_IMG" \
		--verify
}

# Main -----------------------------------------------------------------------
# Adopt an existing build tree created before stamps were introduced.
if [[ ! -f "$SRC/.wayne-stamp" && ! -f "$BUILD/.wayne-stamp" &&
	-f "$SRC/arch/arm64/boot/dts/qcom/sdm660-xiaomi-wayne.dts" &&
	-s "$IMAGE_GZ" && -s "$DTB" ]]; then
	printf '%s\n' "$STAMP" > "$SRC/.wayne-stamp"
	printf '%s\n' "$STAMP" > "$BUILD/.wayne-stamp"
fi

prepare_source
build_kernel
KREL=$(kernel_release)
stage_modules "$KREL"
make_vendor_img "$KREL"
prepare_initramfs
make_boot_img

echo "==> Done: $BOOT_IMG"
echo "==> Done: $VENDOR_IMG"
