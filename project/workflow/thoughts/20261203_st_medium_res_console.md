---
type: code
band: v1.0
depends_on: [fbcon_st_console]
summary: |
  ST medium resolution (640x200, 4 colours, interleaved planes) as a second text mode of the
  console driver, for the stock STF on a colour monitor or TV. Needs iplan2p2 blitters, a palette,
  the 8x8 font and a Hatari colour-monitor configuration with its own screenshot check.
---

# ST medium resolution text console

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Seeded at the fbcon item's promotion

Decided in the sparring of `completed/20261203_fbcon_st_console.md`: the first console is mono only
and the driver is shaped so medium can be added (a mode table, blitter ops per visual, a palette
hook); medium itself is this item. Reason it exists at all: the initiative's "8 MHz stock ST
boots" criterion is mono-only in practice, while the STF audience sits on SC1224 colour monitors
and TVs. Revises the initiative's "colour modes later if ever" (recorded there in a dated section).

Known work: `atafb_iplan2p2.c` (270 lines, GPLv2) adapted for fillrect / copyarea / imageblit on
two interleaved planes; palette registers $FFFF8240-$FFFF8246 for the four colours; the 8x8 font
(80x25 at 200 lines); on a low-resolution screen (colour TOS default) the kernel decides whether
to switch $FFFF8260 to medium itself or refuse; Hatari `--monitor rgb` with the desktop INF set
to medium, and the glyph matcher taught the 2-bpp pixel-to-colour mapping. Low resolution
(320x200, 40 columns) is not planned.
