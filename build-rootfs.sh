#!/usr/bin/env bash
# Build a generic postmarketOS root filesystem and pack it as userdata.img.
# Does not use pmbootstrap: package installation is done directly with apk.static.
set -euo pipefail
export PATH="$PATH:/usr/sbin:/sbin"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$ROOT/work"
ROOTFS="$WORK/rootfs"
ROOTFS_FILES="$ROOT/rootfs-files"
ROOTFS_FRAGMENTS="$ROOT/rootfs-fragments"
ROOTFS_TEMPLATES="$ROOT/rootfs-templates"
USERDATA_IMG="$ROOT/userdata.img"
USERDATA_RAW="$WORK/userdata.raw.img"
APK_CACHE="$WORK/apk-cache"
APK="$WORK/rootfs-apk-static/sbin/apk.static"

PMOS_CHANNEL="${PMOS_CHANNEL:-v26.12}"
ALPINE_BRANCH="${ALPINE_BRANCH:-v3.25}"
PMOS_MIRROR="${PMOS_MIRROR:-http://mirror.nura.eco/postmarketos}"
ALPINE_MIRROR="${ALPINE_MIRROR:-https://dl-cdn.alpinelinux.org/alpine}"
PMOS_UI="${PMOS_UI:-plasma-mobile}"
PMOS_USER="${PMOS_USER:-user}"
PMOS_PASSWORD="${PMOS_PASSWORD:-147147}"
PMOS_HOSTNAME="${PMOS_HOSTNAME:-postmarketos}"
PMOS_EXTRA_PACKAGES="${PMOS_EXTRA_PACKAGES:-}"
USERDATA_SIZE_MB="${USERDATA_SIZE_MB:-1024}"

ALPINE_VERSION="${ALPINE_VERSION:-3.25.1}"
ALPINE_URL="https://dl-cdn.alpinelinux.org/alpine/v3.25/releases/aarch64/alpine-minirootfs-${ALPINE_VERSION}-aarch64.tar.gz"
ALPINE_TAR="$WORK/downloads/alpine-minirootfs-${ALPINE_VERSION}-aarch64.tar.gz"
ALPINE_SHA256="${ALPINE_SHA256:-ec3045bc27d4fdb0a6f4405f7f8a71058477832225c03f853f062e949d442964}"
APK_STATIC_VERSION="${APK_STATIC_VERSION:-3.0.14-r0}"
APK_STATIC_URL="https://dl-cdn.alpinelinux.org/alpine/${ALPINE_BRANCH}/main/x86_64/apk-tools-static-${APK_STATIC_VERSION}.apk"
APK_STATIC_TAR="$WORK/downloads/apk-tools-static-${APK_STATIC_VERSION}-x86_64.apk"
APK_STATIC_SHA256="${APK_STATIC_SHA256:-f5c79815ca3c559d4d10aa242282a59922f6c641a90006ecd9e1ae1593451db7}"

die() { echo "error: $*" >&2; exit 1; }
fetch() {
	local url="$1" out="$2" sha="$3"
	if [[ ! -s "$out" ]] || ! printf '%s  %s\n' "$sha" "$out" | sha256sum -c - >/dev/null 2>&1; then
		rm -f "$out"
		curl -fL --retry 3 -o "$out.tmp" "$url"
		mv "$out.tmp" "$out"
		printf '%s  %s\n' "$sha" "$out" | sha256sum -c -
	fi
}

[[ "$(id -u)" == 0 ]] || die "run as root: sudo $0"
mkdir -p "$WORK/downloads" "$APK_CACHE"
for tool in mke2fs e2fsck img2simg simg2img curl tar chroot; do
	command -v "$tool" >/dev/null 2>&1 || die "$tool not found"
done
[[ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]] ||
	die "qemu-aarch64 binfmt_misc is not registered; install qemu-user-binfmt"
[[ -f "$ROOT/keys/build.postmarketos.org.rsa.pub" ]] || die "missing keys/build.postmarketos.org.rsa.pub"

fetch "$ALPINE_URL" "$ALPINE_TAR" "$ALPINE_SHA256"
fetch "$APK_STATIC_URL" "$APK_STATIC_TAR" "$APK_STATIC_SHA256"
if [[ ! -x "$APK" ]]; then
	rm -rf "$WORK/rootfs-apk-static"
	mkdir -p "$WORK/rootfs-apk-static"
	tar -xzf "$APK_STATIC_TAR" -C "$WORK/rootfs-apk-static" 2>/dev/null
fi
[[ -x "$APK" ]] || die "apk.static not found in $APK_STATIC_TAR"

echo "==> Extracting Alpine minirootfs ${ALPINE_VERSION}"
if [[ -d "$ROOTFS" ]]; then
	chmod -R u+rwX "$ROOTFS" 2>/dev/null || true
fi
rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"
tar -xzf "$ALPINE_TAR" -C "$ROOTFS"
mkdir -p "$ROOTFS/etc/apk/keys" "$ROOTFS/usr/share/apk/keys"
install -m 0644 "$ROOT/keys/build.postmarketos.org.rsa.pub" "$ROOTFS/etc/apk/keys/"
install -m 0644 "$ROOT/keys/build.postmarketos.org.rsa.pub" "$ROOTFS/usr/share/apk/keys/"
cat > "$ROOTFS/etc/apk/repositories" <<EOF
${PMOS_MIRROR}/${PMOS_CHANNEL}
${ALPINE_MIRROR}/${ALPINE_BRANCH}/main
${ALPINE_MIRROR}/${ALPINE_BRANCH}/community
EOF

PACKAGES=(postmarketos-base postmarketos-base-openrc
	postmarketos-base-ui-wifi-wpa_supplicant
	"postmarketos-ui-${PMOS_UI}" "postmarketos-ui-${PMOS_UI}-openrc"
	bluez bluez-openrc
	iio-sensor-proxy iio-sensor-proxy-openrc
	modemmanager modemmanager-openrc
	urfkill urfkill-openrc
	polkit-elogind
	alsa-utils pipewire-pulse
	libcamera libcamera-ipa libcamera-tools libcamera-gstreamer
	pipewire-spa-libcamera)
if [[ "$PMOS_UI" == "plasma-mobile" ]]; then
	PACKAGES+=(plasma-camera
		postmarketos-ui-plasma-mobile-extras
		postmarketos-ui-plasma-mobile-web
		postmarketos-ui-plasma-mobile-extras-web)
fi
if [[ -n "$PMOS_EXTRA_PACKAGES" ]]; then
	read -r -a _extra <<< "$PMOS_EXTRA_PACKAGES"
	PACKAGES+=("${_extra[@]}")
fi
printf '%s\n' "${PACKAGES[@]}" > "$ROOTFS/etc/apk/world"

echo "==> Installing postmarketOS ${PMOS_CHANNEL} (UI: ${PMOS_UI})"
"$APK" --root "$ROOTFS" --arch aarch64 \
	--repositories-file "$ROOTFS/etc/apk/repositories" \
	--keys-dir "$ROOTFS/etc/apk/keys" --cache-dir "$APK_CACHE" \
	add "${PACKAGES[@]}"
chmod 0755 "$ROOTFS"

# Enable the generic hardware support daemons installed above.
for svc in elogind polkit bluetooth iio-sensor-proxy modemmanager urfkill tinydm; do
	if [[ -x "$ROOTFS/etc/init.d/$svc" ]]; then
		ln -sf "/etc/init.d/$svc" "$ROOTFS/etc/runlevels/default/$svc"
	fi
done

# polkit is managed by OpenRC (and pulled in by ModemManager).  Its system
# D-Bus activation file can start a second polkitd concurrently during boot,
# which then exits with "Lost the name org.freedesktop.PolicyKit1"; disable
# D-Bus activation so the OpenRC service is the single daemon instance.
polkit_dbus="$ROOTFS/usr/share/dbus-1/system-services/org.freedesktop.PolicyKit1.service"
if [[ -f "$polkit_dbus" ]]; then
	mv "$polkit_dbus" "$polkit_dbus.disabled"
fi

# Copy static rootfs configuration files from the repository overlay.
if [[ -d "$ROOTFS_FILES" ]]; then
	cp -R "$ROOTFS_FILES/." "$ROOTFS/"
fi

# /dev/fuse is needed by xdg-document-portal and other sandboxed helpers.
if [[ -f "$ROOTFS/etc/modules" ]] && ! grep -qx 'fuse' "$ROOTFS/etc/modules"; then
	cat "$ROOTFS_FRAGMENTS/etc/modules" >> "$ROOTFS/etc/modules"
fi

# Keep an elogind sleep inhibitor active even when no SSH session is open.
if [[ -f "$ROOTFS/etc/sleep-inhibitor.conf" ]] &&
	! grep -q 'inhibit-suspend' "$ROOTFS/etc/sleep-inhibitor.conf"; then
	cat "$ROOTFS_FRAGMENTS/etc/sleep-inhibitor.conf" >> "$ROOTFS/etc/sleep-inhibitor.conf"
fi

ROOT_UUID="$(uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid)"
echo "==> Configuring rootfs"
echo "$PMOS_HOSTNAME" > "$ROOTFS/etc/hostname"
sed "s/@PMOS_HOSTNAME@/${PMOS_HOSTNAME}/g" "$ROOTFS_TEMPLATES/etc/hosts" > "$ROOTFS/etc/hosts"
sed "s/@ROOT_UUID@/${ROOT_UUID}/g" "$ROOTFS_TEMPLATES/etc/fstab" > "$ROOTFS/etc/fstab"

# Add the requested user, its home directory, group memberships and sudo rule.
if ! chroot "$ROOTFS" /bin/sh -c "id '$PMOS_USER' >/dev/null 2>&1"; then
	chroot "$ROOTFS" /bin/sh -c "adduser -D -u 10000 -s /bin/ash '$PMOS_USER'"
	chmod 0700 "$ROOTFS/home/$PMOS_USER"
	for grp in wheel audio video input render netdev plugdev; do
		chroot "$ROOTFS" /bin/sh -c \
			"grep -q '^${grp}:' /etc/group && addgroup '$PMOS_USER' '$grp' 2>/dev/null || true"
	done
	printf '%s:%s\n' "$PMOS_USER" "$PMOS_PASSWORD" |
		chroot "$ROOTFS" /bin/busybox chpasswd
fi
USER_UID=$(chroot "$ROOTFS" id -u "$PMOS_USER")
USER_GID=$(chroot "$ROOTFS" id -g "$PMOS_USER")
if [[ -f "$ROOTFS/etc/conf.d/tinydm" ]]; then
	if grep -q '^AUTOLOGIN_UID=' "$ROOTFS/etc/conf.d/tinydm"; then
		sed -i "s/^AUTOLOGIN_UID=.*/AUTOLOGIN_UID=${USER_UID}/" \
			"$ROOTFS/etc/conf.d/tinydm"
	else
		echo "AUTOLOGIN_UID=${USER_UID}" >> "$ROOTFS/etc/conf.d/tinydm"
	fi
fi

# Enable the per-user session services.  OpenRC's pam_openrc module starts the
# user.<name> instance (openrc-user) on login, including tinydm autologin, and
# imports the boot runlevel environment into the session; do not symlink
# user.<name> into a system runlevel.  The session D-Bus daemon and PipeWire
# stack start in the user boot runlevel so they are ready before the login
# session continues; portals are supervised in the default runlevel.
if [[ -d "$ROOTFS/etc/user/init.d" ]]; then
	USER_RC="$ROOTFS/home/$PMOS_USER/.config/rc/runlevels"
	mkdir -p "$USER_RC/boot" "$USER_RC/default"
	for svc in dbus pipewire wireplumber pipewire-pulse; do
		if [[ -x "$ROOTFS/etc/user/init.d/$svc" ]]; then
			ln -sf "/etc/user/init.d/$svc" "$USER_RC/boot/$svc"
		fi
	done
	for svc in xdg-desktop-portal xdg-document-portal xdg-permission-store; do
		if [[ -x "$ROOTFS/etc/user/init.d/$svc" ]]; then
			ln -sf "/etc/user/init.d/$svc" "$USER_RC/default/$svc"
		fi
	done
	chown -hR "$USER_UID:$USER_GID" "$ROOTFS/home/$PMOS_USER/.config"
fi
if [[ -x "$ROOTFS/usr/bin/sudo" ]]; then
	mkdir -p "$ROOTFS/etc/sudoers.d"
	echo "$PMOS_USER ALL=(ALL:ALL) ALL" > "$ROOTFS/etc/sudoers.d/90-pmos"
	chmod 0440 "$ROOTFS/etc/sudoers.d/90-pmos"
elif [[ -x "$ROOTFS/usr/bin/doas" ]]; then
	echo "permit persist :wheel" >> "$ROOTFS/etc/doas.conf"
fi

# Serial rescue/getty on the debug UART.
if ! grep -q '^ttyMSM0::respawn:' "$ROOTFS/etc/inittab"; then
	cat "$ROOTFS_FRAGMENTS/etc/inittab" >> "$ROOTFS/etc/inittab"
fi

echo "==> Creating userdata.img"
need_kb=$(du -sk "$ROOTFS" | awk '{print $1}')
size_mb=$(( (need_kb + 1023) / 1024 + 256 ))
if (( size_mb < USERDATA_SIZE_MB )); then
	size_mb="$USERDATA_SIZE_MB"
fi
rm -f "$USERDATA_RAW" "$USERDATA_IMG"
truncate -s "${size_mb}M" "$USERDATA_RAW"
mke2fs -q -t ext4 -L userdata -U "$ROOT_UUID" -d "$ROOTFS" "$USERDATA_RAW"
e2fsck -fn "$USERDATA_RAW" >/dev/null
img2simg "$USERDATA_RAW" "$USERDATA_IMG" 4096
rm -f "$WORK/userdata.roundtrip.img"
simg2img "$USERDATA_IMG" "$WORK/userdata.roundtrip.img"
cmp "$USERDATA_RAW" "$WORK/userdata.roundtrip.img"
rm -f "$USERDATA_RAW" "$WORK/userdata.roundtrip.img"
echo "    userdata.img: sparse, ${size_mb} MiB raw, UI ${PMOS_UI}, user ${PMOS_USER}, UUID ${ROOT_UUID}"
if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != root ]]; then
	chown "$SUDO_USER:" "$USERDATA_IMG" 2>/dev/null || true
fi
echo "==> Done: $USERDATA_IMG"
