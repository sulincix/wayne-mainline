ROOT_DEV=$(find_part userdata || true)
if [ -z "$ROOT_DEV" ]; then
	rescue_shell "userdata partition not found"
fi

log_msg "checking userdata filesystem on $ROOT_DEV"
if command -v e2fsck >/dev/null 2>&1; then
	e2fsck -fy "$ROOT_DEV" >/dev/kmsg 2>&1
	fsck_rc=$?
	log_msg "e2fsck -fy exited with $fsck_rc"
else
	log_msg "e2fsck not available; skipping userdata check"
fi

log_msg "resizing userdata filesystem on $ROOT_DEV"
if command -v resize2fs >/dev/null 2>&1; then
	if resize2fs "$ROOT_DEV" >/dev/kmsg 2>&1; then
		log_msg "userdata filesystem resized"
	else
		log_msg "resize2fs failed on userdata; continuing without resize"
	fi
else
	log_msg "resize2fs not available; skipping userdata resize"
fi

mkdir -p /newroot
if ! mount -t ext4 -o rw "$ROOT_DEV" /newroot 2>/dev/null &&
   ! mount -t ext4 -o ro "$ROOT_DEV" /newroot 2>/dev/null &&
   ! mount -t auto -o ro "$ROOT_DEV" /newroot 2>/dev/null; then
	rescue_shell "failed to mount userdata ($ROOT_DEV)"
fi
log_msg "mounted userdata at /newroot ($ROOT_DEV)"
