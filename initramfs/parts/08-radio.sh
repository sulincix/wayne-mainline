if [ -x /usr/bin/wayne-radio-start ]; then
	R=/newroot/var/lib/wayne-radio
	mkdir -p "$R/bin" "$R/lib"
	cp /usr/bin/rmtfs /usr/bin/tqftpserv /usr/bin/diag-router "$R/bin/" 2>/dev/null
	cp /usr/bin/btmgmt "$R/bin/" 2>/dev/null
	cp /usr/bin/wayne-radio-start "$R/start-radio" 2>/dev/null
	for f in /lib/ld-musl-aarch64.so.1 /usr/lib/ld-musl-aarch64.so.1; do
		[ -f "$f" ] && { cat "$f" > "$R/lib/ld-musl-aarch64.so.1"; break; }
	done
	ln -sf ld-musl-aarch64.so.1 "$R/lib/libc.musl-aarch64.so.1"
	for lib in libqrtr.so.1 libudev.so.1 libzstd.so.1 \
		libglib-2.0.so.0 libintl.so.8 libpcre2-8.so.0 libreadline.so.8 \
		libncursesw.so.6 libtinfo.so.6 libgcc_s.so.1 libz.so.1; do
		for d in /lib /usr/lib; do
			[ -e "$d/$lib" ] && { cat "$d/$lib" > "$R/lib/$lib"; break; }
		done
	done
	chmod 0755 "$R/start-radio" "$R/bin/"* "$R/lib/ld-musl-aarch64.so.1"
	setsid chroot /newroot /bin/sh /var/lib/wayne-radio/start-radio "$BT_MAC" \
		</newroot/dev/null >/newroot/dev/null 2>&1 &
fi
