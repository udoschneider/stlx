#!/usr/bin/env python3
"""Wrap a flat m68k ELF executable as a GEMDOS program (.PRG / .TTP / .TOS).

Usage: mkprg.py <in.elf> <out.ttp>

The ELF must be linked at 0 with .text (code and read-only data), .data and
.bss in that order (loader/ttp.ld), and it must be position independent
(gcc -mpcrel, pc-relative branches only): the program written here has an
empty relocation table, so TOS loads it anywhere and fixes nothing up. The
empty table (one zero longword) is written rather than relying on the
ABSFLAG header word, which some TOS versions ignore.

The 28-byte header: magic 0x601a, text length, data length, bss length,
symbol table length (0), a reserved long, PRGFLAGS and ABSFLAG. PRGFLAGS 1
is "fastload": TOS clears only the bss, not the whole TPA, which on a 4 MB
machine saves a visible fraction of a second at 8 MHz.
"""
import struct
import sys

PRGFLAGS_FASTLOAD = 1


def sections(elf: bytes) -> dict:
    if elf[:4] != b"\x7fELF" or elf[4] != 1 or elf[5] != 2:
        sys.exit("mkprg: not a 32-bit big-endian ELF file")
    shoff, = struct.unpack_from(">I", elf, 0x20)
    shentsize, shnum, shstrndx = struct.unpack_from(">HHH", elf, 0x2E)
    hdrs = [struct.unpack_from(">IIIIIIIIII", elf, shoff + i * shentsize)
            for i in range(shnum)]
    stroff = hdrs[shstrndx][4]
    out = {}
    for name, typ, flags, addr, off, size, *_ in hdrs:
        end = elf.index(b"\0", stroff + name)
        sname = elf[stroff + name:end].decode()
        out[sname] = (typ, addr, off, size)
    return out


def main(src: str, dst: str) -> None:
    with open(src, "rb") as f:
        elf = f.read()
    sec = sections(elf)
    if ".text" not in sec or sec[".text"][1] != 0:
        sys.exit("mkprg: .text must be linked at address 0")
    _, _, toff, tsize = sec[".text"]
    daddr, doff, dsize = (sec[".data"][1:] if ".data" in sec else (tsize, 0, 0))
    baddr, bsize = (sec[".bss"][1], sec[".bss"][3]) if ".bss" in sec else (daddr + dsize, 0)
    if daddr < tsize or baddr < daddr + dsize:
        sys.exit("mkprg: sections overlap or are out of order")
    text = elf[toff:toff + tsize] + b"\0" * (daddr - tsize)
    data = elf[doff:doff + dsize] + b"\0" * (baddr - daddr - dsize)
    if len(data) % 2:
        data += b"\0"
    header = struct.pack(">HIIIIIIH", 0x601A, len(text), len(data), bsize,
                         0, 0, PRGFLAGS_FASTLOAD, 0)
    assert len(header) == 28
    with open(dst, "wb") as f:
        f.write(header + text + data + b"\0\0\0\0")
    print(f"{dst}: text {len(text)}, data {len(data)}, bss {bsize} bytes")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
