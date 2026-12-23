if [ -n "$WLAN_MAC" ]; then
	if wait_for_path /newroot/sys/class/net/wlan0 150 0.1; then
		i=0
		while [ "$i" -lt 20 ]; do
			if /bin/busybox ip link set dev wlan0 down 2>/dev/null &&
			   /bin/busybox ip link set dev wlan0 address "$WLAN_MAC" 2>/dev/null; then
				log_msg "set wlan0 MAC to $WLAN_MAC"
				break
			fi
			sleep 0.2
			i=$((i + 1))
		done
		[ "$i" -lt 20 ] || log_msg "failed to set wlan0 MAC"
	else
		log_msg "wlan0 did not appear; skipping WLAN MAC"
	fi
fi

if [ -c /newroot/dev/ttyGS0 ]; then
	shell=""
	for s in /bin/sh /bin/bash /usr/bin/bash; do
		if [ -x "/newroot$s" ]; then
			shell="$s"
			break
		fi
	done
	if [ -n "$shell" ]; then
		setsid sh -c 'exec chroot /newroot "$1" </newroot/dev/ttyGS0 >/newroot/dev/ttyGS0 2>&1' sh "$shell" &
		sleep 1
		log_msg "started USB ACM root shell ($shell)"
	fi
fi

log_msg "starting $INIT from userdata"
exec switch_root /newroot "$INIT"
