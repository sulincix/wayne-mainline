log_msg() {
	if [ -w /dev/kmsg ]; then
		echo "wayne-initramfs: $*" > /dev/kmsg 2>/dev/null || true
	elif [ -w /newroot/dev/kmsg ]; then
		echo "wayne-initramfs: $*" > /newroot/dev/kmsg 2>/dev/null || true
	fi
}

wait_for_path() {
	path="$1"
	tries="${2:-150}"
	interval="${3:-0.1}"
	i=0
	while [ ! -e "$path" ] && [ "$i" -lt "$tries" ]; do
		sleep "$interval"
		i=$((i + 1))
	done
	[ -e "$path" ]
}

rescue_shell() {
	echo "wayne initramfs: $*"
	log_msg "rescue shell: $*"
	echo "Dropping to rescue shell (display/serial/USB ACM)."
	if wait_for_path /dev/ttyGS0 10 1; then
		echo "wayne initramfs: $*" > /dev/ttyGS0 2>/dev/null || true
		( setsid sh -c 'exec sh </dev/ttyGS0 >/dev/ttyGS0 2>&1' ) &
	fi
	exec sh
}

find_part() {
	name="$1"
	i=0
	while [ "$i" -lt 30 ]; do
		for uevent in /sys/class/block/*/uevent; do
			[ -f "$uevent" ] || continue
			if grep -q "^PARTNAME=${name}$" "$uevent"; then
				dev="/dev/$(basename "$(dirname "$uevent")")"
				if [ -b "$dev" ]; then
					echo "$dev"
					return 0
				fi
			fi
		done
		if [ -e "/dev/disk/by-partlabel/${name}" ]; then
			echo "/dev/disk/by-partlabel/${name}"
			return 0
		fi
		i=$((i + 1))
		sleep 1
	done
	return 1
}

bind_dir() {
	src="$1"
	dst="$2"
	if [ ! -d "$src" ]; then
		log_msg "bind source not found: $src"
		return 0
	fi
	mkdir -p "$dst"
	if mount --bind "$src" "$dst" 2>/dev/null; then
		log_msg "bind-mounted $src at $dst"
	else
		log_msg "failed to bind-mount $src at $dst"
	fi
}
