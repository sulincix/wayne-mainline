# Persist stores Qualcomm's Bluetooth MAC as little-endian bytes while the
# WLAN MAC file is already in network order.
read_mac_reversed() {
	file="$1"
	skip="${2:-0}"
	set -- $(/bin/busybox od -An -tu1 -j "$skip" -N6 "$file" 2>/dev/null)
	[ "$#" -eq 6 ] || return 1
	[ "$1" -ne 0 ] || return 1
	printf '%02X:%02X:%02X:%02X:%02X:%02X' "$6" "$5" "$4" "$3" "$2" "$1"
}

read_mac_direct() {
	file="$1"
	set -- $(/bin/busybox od -An -tu1 -N6 "$file" 2>/dev/null)
	[ "$#" -eq 6 ] || return 1
	[ "$1" -ne 0 ] || return 1
	printf '%02X:%02X:%02X:%02X:%02X:%02X' "$1" "$2" "$3" "$4" "$5" "$6"
}

BT_MAC=""
WLAN_MAC=""
PERSIST_DEV=$(find_part persist || true)
if [ -n "$PERSIST_DEV" ]; then
	mkdir -p /persist
	if mount -t ext4 -o ro "$PERSIST_DEV" /persist 2>/dev/null ||
	   mount -t auto -o ro "$PERSIST_DEV" /persist 2>/dev/null; then
		BT_MAC=$(read_mac_reversed /persist/wlan_bt/bt.mac || true)
		if [ -z "$BT_MAC" ]; then
			BT_MAC=$(read_mac_reversed /persist/bluetooth/.bt_nv.bin 3 || true)
		fi
		WLAN_MAC=$(read_mac_direct /persist/wlan_bt/wlan.mac || true)
		umount /persist 2>/dev/null || true
		log_msg "persist MACs: BT=${BT_MAC:-none} WLAN=${WLAN_MAC:-none}"
	else
		log_msg "failed to mount persist ($PERSIST_DEV)"
	fi
else
	log_msg "persist partition not found"
fi
