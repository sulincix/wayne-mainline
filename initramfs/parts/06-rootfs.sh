if [ -n "$VENDOR_DEV" ] && [ -d /vendor ]; then
	bind_dir /vendor /newroot/vendor
	bind_dir /vendor/lib/modules /newroot/lib/modules
	bind_dir /vendor/lib/firmware /newroot/lib/firmware
fi

if [ -d /usr/share/wayne/rootfs ] &&
   [ ! -e /newroot/etc/wayne-rootfs-overlay.done ]; then
	if cp -a /usr/share/wayne/rootfs/. /newroot/; then
		: > /newroot/etc/wayne-rootfs-overlay.done
		log_msg "installed rootfs overlay on first boot"
	else
		log_msg "failed to install rootfs overlay"
	fi
fi

INIT=""
for cand in /sbin/init /usr/lib/systemd/systemd /bin/init; do
	if [ -x "/newroot${cand}" ]; then
		INIT="$cand"
		break
	fi
done
if [ -z "$INIT" ]; then
	rescue_shell "no init found on userdata"
fi
