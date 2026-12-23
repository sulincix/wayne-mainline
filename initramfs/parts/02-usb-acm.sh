mkdir -p /sys/kernel/config 2>/dev/null || true
mount -t configfs none /sys/kernel/config 2>/dev/null || true
g=/sys/kernel/config/usb_gadget/wayne
mkdir -p "$g" 2>/dev/null || true
echo 0x1d6b > "$g/idVendor" 2>/dev/null || true
echo 0x0104 > "$g/idProduct" 2>/dev/null || true
mkdir -p "$g/strings/0x409" "$g/configs/c.1/strings/0x409" 2>/dev/null || true
echo wayne > "$g/strings/0x409/serialnumber" 2>/dev/null || true
echo Xiaomi > "$g/strings/0x409/manufacturer" 2>/dev/null || true
echo "Mi 6X" > "$g/strings/0x409/product" 2>/dev/null || true
echo ACM > "$g/configs/c.1/strings/0x409/configuration" 2>/dev/null || true
mkdir -p "$g/functions/acm.usb0" 2>/dev/null || true
if [ -d "$g/functions/acm.usb0" ] && [ ! -e "$g/configs/c.1/acm.usb0" ]; then
	ln -s "$g/functions/acm.usb0" "$g/configs/c.1/acm.usb0" 2>/dev/null || true
fi
udc=""
for u in /sys/class/udc/*; do
	[ -e "$u" ] || continue
	udc=$(basename "$u")
	echo "$udc" > "$g/UDC" 2>/dev/null || true
	break
done
log_msg "USB ACM gadget setup complete (UDC: ${udc:-none})"
