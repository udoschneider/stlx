#!/usr/bin/env python3
"""Read the text on an ST hi-res screenshot drawn by fbcon with the kernel's
8x16 font, by exact glyph matching (no OCR).

Usage: tools/screen-text.py [-f FONT_C] [-e TEXT]... [-q] SHOT.png
  -f FONT_C  the kernel's font source (default build/linux/lib/fonts/font_8x16.c)
  -e TEXT    require TEXT on some row (may repeat); exit 1 if any is missing
  -q         print nothing but the verdict lines
  -b         instead of text: check the early marker, the top 16 scan lines
             inverted (mostly dark) over an otherwise light TOS screen

fbcon draws every character cell at an 8-pixel column and a 16-pixel row
boundary from the top left corner, with the glyph bits of the compiled-in
font, so each cell either matches one of the 256 glyphs exactly (in either
polarity: fbcon may draw light on dark) or it is not fbcon's work. The screen
is decoded into 25 rows of 80 characters; a cell matching no glyph prints as
"?" (the cursor cell, TOS's own font, graphics). The decoded rows are printed
so a failure shows what was on the screen.

Exit status: 0 the screen holds fbcon text and every -e TEXT is on some row;
1 the screen holds fbcon text but a TEXT is missing; 2 no cell matches a glyph
(blank screen, TOS screen, or not an fbcon screen at all); 3 usage or a file
that is not a PNG this decoder handles. With -b: 0 when the bar is there, 1
when it is not.

The PNG decoder covers what Hatari writes (8-bit RGB, non-interlaced) and the
other common 8-bit layouts; run with python3 -I, the PNG is untrusted input.
"""
import re
import struct
import sys
import zlib

W, H = 640, 400
CW, CH = 8, 16


def load_font(path):
    src = open(path).read()
    src = re.sub(r"/\*.*?\*/", "", src, flags=re.S)
    body = src[src.index("FONTDATAMAX, 0 }"):]
    data = [int(x, 16) for x in re.findall(r"0x([0-9a-fA-F]{2})\s*,", body)]
    if len(data) < 256 * CH:
        raise SystemExit("font source has %d bytes, expected %d" % (len(data), 256 * CH))
    return [bytes(data[i * CH:(i + 1) * CH]) for i in range(256)]


def read_png(path):
    """Return (width, height, rows) with rows as lists of 1 (dark) / 0 (light)."""
    f = open(path, "rb").read()
    if f[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit("%s is not a PNG" % path)
    pos, idat, ihdr = 8, [], None
    while pos < len(f):
        length, ctype = struct.unpack(">I4s", f[pos:pos + 8])
        chunk = f[pos + 8:pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            ihdr = struct.unpack(">IIBBBBB", chunk)
        elif ctype == b"PLTE":
            plte = chunk
        elif ctype == b"IDAT":
            idat.append(chunk)
        elif ctype == b"IEND":
            break
    if ihdr is None:
        raise SystemExit("PNG without IHDR")
    width, height, depth, ctype, _, _, interlace = ihdr
    if depth != 8 or interlace:
        raise SystemExit("PNG is %d-bit, interlace %d: only 8-bit non-interlaced handled" % (depth, interlace))
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}.get(ctype)
    if channels is None:
        raise SystemExit("PNG colour type %d not handled" % ctype)
    raw = zlib.decompress(b"".join(idat))
    stride = width * channels
    rows, prev, p = [], bytearray(stride), 0
    for _ in range(height):
        filt = raw[p]
        line = bytearray(raw[p + 1:p + 1 + stride])
        p += 1 + stride
        for i in range(stride):
            a = line[i - channels] if i >= channels else 0
            b = prev[i]
            c = prev[i - channels] if i >= channels else 0
            if filt == 1:
                line[i] = (line[i] + a) & 0xff
            elif filt == 2:
                line[i] = (line[i] + b) & 0xff
            elif filt == 3:
                line[i] = (line[i] + ((a + b) >> 1)) & 0xff
            elif filt == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 0xff
        prev = line
        if ctype == 3:
            lum = [sum(plte[3 * v:3 * v + 3]) // 3 for v in line]
        elif channels >= 3:
            lum = [(line[i] + line[i + 1] + line[i + 2]) // 3 for i in range(0, stride, channels)]
        else:
            lum = [line[i] for i in range(0, stride, channels)]
        rows.append([1 if v < 128 else 0 for v in lum])
    return width, height, rows


def cell_bits(rows, x, y):
    out = []
    for dy in range(CH):
        v = 0
        for dx in range(CW):
            v = (v << 1) | rows[y + dy][x + dx]
        out.append(v)
    return bytes(out)


def decode(rows, glyphs):
    """25 rows of text; None where a cell matches no glyph."""
    # printable codes first, so a glyph shared with a control code (the empty
    # cell is both NUL and space) decodes as the printable one
    index = {}
    for code in list(range(32, 127)) + [c for c in range(256) if not 32 <= c < 127]:
        g = glyphs[code]
        index.setdefault(g, code)
        index.setdefault(bytes(b ^ 0xff for b in g), code)
    text, matched = [], 0
    for cy in range(H // CH):
        line = []
        for cx in range(W // CW):
            code = index.get(cell_bits(rows, cx * CW, cy * CH))
            if code is None:
                line.append(None)
            else:
                matched += 1 if code != 32 else 0
                line.append(chr(code) if 32 <= code < 127 else ".")
        text.append(line)
    return text, matched


def main(argv):
    font = "build/linux/lib/fonts/font_8x16.c"
    expect, quiet, shot, bar = [], False, None, False
    args = argv[1:]
    while args:
        a = args.pop(0)
        if a == "-f" and args:
            font = args.pop(0)
        elif a == "-e" and args:
            expect.append(args.pop(0))
        elif a == "-q":
            quiet = True
        elif a == "-b":
            bar = True
        elif a.startswith("-"):
            print(__doc__, file=sys.stderr)
            return 3
        else:
            shot = a
    if shot is None:
        print(__doc__, file=sys.stderr)
        return 3
    glyphs = load_font(font)
    width, height, rows = read_png(shot)
    if width < W or height < H:
        print("screenshot is %dx%d, need at least %dx%d" % (width, height, W, H), file=sys.stderr)
        return 3
    if bar:
        top = sum(sum(r) for r in rows[:16]) / (16.0 * W)
        rest = sum(sum(r) for r in rows[16:H]) / ((H - 16.0) * W)
        print("screen-text: dark pixels: top 16 lines %.0f%%, the rest %.0f%%" % (100 * top, 100 * rest))
        if top > 0.5 and rest < 0.5:
            print("screen-text: the early marker bar is there")
            return 0
        print("screen-text: no marker bar")
        return 1
    text, matched = decode(rows, glyphs)
    lines = ["".join(c if c is not None else "?" for c in line).rstrip() for line in text]
    if not quiet:
        for i, line in enumerate(lines):
            print("%2d|%s" % (i, line))
    if matched == 0:
        print("screen-text: no fbcon text on the screen")
        return 2
    missing = [t for t in expect if not any(t in line for line in lines)]
    for t in missing:
        print("screen-text: missing: %s" % t)
    if missing:
        return 1
    print("screen-text: fbcon text on the screen%s" % (", all expected text found" if expect else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
