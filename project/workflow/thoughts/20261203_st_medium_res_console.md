---
type: code
band: v1.0
depends_on: [fbcon_st_console]
summary: |
  ST medium resolution (640x200, 4 colours, interleaved planes) as a second text mode of the
  console driver, for the stock STF on a colour monitor or TV. Needs two-plane glyph drawing in
  atarist_con.c, a palette, the 8x8 font and a Hatari colour-monitor configuration with its own screenshot check.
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

## 2026-12-27: The console is no longer a framebuffer

`drivers/video/console/atarist_con.c` (patch 0017) replaced fbcon and `atarist_fb`, see
`thoughts/20261203_console_output_cost.md`. Medium resolution is now glyph drawing for two planes in
that driver; the fbdev blitters listed above are not needed. An 8-line text row is also 1280 bytes
(160 x 8), so the scroll by the Shifter's base carries over.
