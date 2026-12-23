VENDOR_DEV=$(find_part vendor || true)
if [ -n "$VENDOR_DEV" ]; then
	mkdir -p /vendor
	if mount -t ext4 -o ro "$VENDOR_DEV" /vendor 2>/dev/null ||
	   mount -t auto -o ro "$VENDOR_DEV" /vendor 2>/dev/null; then
		log_msg "mounted vendor at /vendor ($VENDOR_DEV)"
		bind_dir /vendor/lib/modules /lib/modules
		bind_dir /vendor/lib/firmware /lib/firmware
	else
		log_msg "failed to mount vendor ($VENDOR_DEV)"
	fi
else
	log_msg "vendor partition not found"
fi

for mod in msm panel-novatek-nt36672a novatek-nvt-ts \
	dwc3-qcom phy-qcom-qusb2 qcom-q6v5-mss ath10k_snoc \
	rmtfs_mem qcom_pd_mapper qrtr-smd; do
	if modprobe "$mod" 2>/dev/null; then
		log_msg "loaded module $mod"
	else
		log_msg "module $mod not loaded"
	fi
done
