mount -t devtmpfs devtmpfs /dev 2>/dev/null
mkdir -p /dev/pts /dev/shm
mount -t devpts devpts /dev/pts 2>/dev/null
mount -t proc proc /proc
mount -t sysfs sysfs /sys

if [ -w /proc/sys/kernel/hotplug ]; then
	echo /sbin/mdev > /proc/sys/kernel/hotplug
fi
mdev -s 2>/dev/null

mkdir -p /dev/disk/by-partlabel
for uevent in /sys/class/block/*/uevent; do
	[ -f "$uevent" ] || continue
	partname=""
	devname=""
	while IFS='=' read -r key val; do
		[ "$key" = "PARTNAME" ] && partname="$val"
		[ "$key" = "DEVNAME" ] && devname="$val"
	done < "$uevent"
	if [ -n "$partname" ] && [ -n "$devname" ]; then
		ln -sf "../../$devname" "/dev/disk/by-partlabel/$partname"
	fi
done
