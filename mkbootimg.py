#!/usr/bin/env python3
"""Create and verify an Android boot image (header v0) for Xiaomi Mi 6X."""

import argparse
import hashlib
import struct
import sys

PAGE = 4096
BASE = 0x00000000
KERNEL_OFFSET = 0x00008000
RAMDISK_OFFSET = 0x01000000
TAGS_OFFSET = 0x00000100
HEADER_V0_SIZE = 1632


def pad(data: bytes, page: int = PAGE) -> bytes:
    return data + b"\0" * ((page - len(data) % page) % page)


def build_header(kernel: bytes, ramdisk: bytes, cmdline: str) -> bytes:
    cmdline_bytes = cmdline.encode()
    if len(cmdline_bytes) > 512:
        raise ValueError("cmdline longer than 512 bytes")

    hdr = b"ANDROID!"
    hdr += struct.pack("<I", len(kernel))
    hdr += struct.pack("<I", BASE + KERNEL_OFFSET)
    hdr += struct.pack("<I", len(ramdisk))
    hdr += struct.pack("<I", BASE + RAMDISK_OFFSET if ramdisk else 0)
    hdr += struct.pack("<I", 0)  # second_size
    hdr += struct.pack("<I", 0)  # second_addr
    hdr += struct.pack("<I", BASE + TAGS_OFFSET)
    hdr += struct.pack("<I", PAGE)
    hdr += struct.pack("<I", 0)  # header_version = 0
    hdr += struct.pack("<I", 0)  # os_version
    hdr += b"\0" * 16  # name
    hdr += cmdline_bytes.ljust(512, b"\0")
    sha = hashlib.sha1()
    sha.update(kernel)
    sha.update(ramdisk)
    hdr += sha.digest().ljust(32, b"\0")
    hdr += b"\0" * 1024  # extra_cmdline
    if len(hdr) != HEADER_V0_SIZE:
        raise AssertionError(f"unexpected header size: {len(hdr)}")
    return hdr


def verify(path: str) -> None:
    data = open(path, "rb").read()
    if data[:8] != b"ANDROID!":
        raise SystemExit("bad boot image magic")
    fields = struct.unpack_from("<10I", data, 8)
    ksize, kaddr, rsize, raddr, ssize, saddr, tags, page, hver, osver = fields
    print(
        f"boot.img: {len(data)} bytes, kernel={ksize} @ {kaddr:#x}, "
        f"ramdisk={rsize} @ {raddr:#x}, page={page}, header_version={hver}"
    )
    print(f"sha256(boot.img) = {hashlib.sha256(data).hexdigest()}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--kernel", required=True)
    parser.add_argument("--ramdisk", required=True)
    parser.add_argument("--cmdline", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()

    kernel = open(args.kernel, "rb").read()
    ramdisk = open(args.ramdisk, "rb").read()
    header = build_header(kernel, ramdisk, args.cmdline)

    with open(args.output, "wb") as f:
        f.write(pad(header))
        f.write(pad(kernel))
        f.write(pad(ramdisk))

    if args.verify:
        verify(args.output)
    return 0


if __name__ == "__main__":
    sys.exit(main())
