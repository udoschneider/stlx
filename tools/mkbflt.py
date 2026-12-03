#!/usr/bin/env python3
"""Wrap a raw, position-independent m68k code blob as a bFLT (uClinux flat
binary) version 4 executable with no relocations.

Usage: mkbflt.py <code.bin> <out.bflt>

The whole file is one text segment loaded into RAM (FLAT_FLAG_RAM), which
on a no-MMU kernel is writable, so the program may keep its buffers in it.
A four-byte dummy data segment keeps the loader's data/bss arithmetic
trivially valid. See include/linux/flat.h in the kernel for the layout.
"""
import struct
import sys
import time

FLAT_VERSION = 4
FLAT_FLAG_RAM = 0x0001
HDR_LEN = 64


def main(src: str, dst: str) -> None:
    with open(src, "rb") as f:
        code = f.read()
    code += b"\0" * (-len(code) % 4)
    text_end = HDR_LEN + len(code)
    data = b"\0\0\0\0"
    data_end = text_end + len(data)
    hdr = struct.pack(
        ">4s10I5I",
        b"bFLT",
        FLAT_VERSION,
        HDR_LEN,            # entry: first instruction, right after the header
        text_end,           # data_start
        data_end,           # data_end
        data_end,           # bss_end (no bss)
        4096,               # stack_size
        data_end,           # reloc_start
        0,                  # reloc_count
        FLAT_FLAG_RAM,
        int(time.time()),
        0, 0, 0, 0, 0,
    )
    assert len(hdr) == HDR_LEN
    with open(dst, "wb") as f:
        f.write(hdr + code + data)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
