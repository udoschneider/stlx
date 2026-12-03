---
type: code
band: mvp
depends_on: [ttp_kernel_loader]
summary: |
  On a real ST the kernel is silent until fbcon exists (NatFeats is Hatari-only). A few bytes
  written into the reserved TOS screen page early in config_BSP, and again when init starts,
  would show on the monitor that the jump worked and how far the boot got.
---

# A visible boot marker in the screen RAM for the real machine

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Seed from the loader item

`LINUX.TTP` prints its summary on the TOS screen before the jump, so on a real Mega STE the
last visible thing is the loader's "RAM 4096 KB, ... command line: ..." line. From then on the
kernel writes only to the NatFeats console, which does not exist outside Hatari, until a
framebuffer console lands. The loader already hands the kernel the screen base (`screen` in
`docs/boot-handoff.md`) and the kernel reserves those 32 KB untouched. Cheapest marker: in
`config_BSP` invert the top few scan lines (`screen[0..1279] ^= 0xff`), then draw a second bar
from a `late_initcall` and a third from the first `/init` through `/dev/mem` (not built today) or
a kernel-side hook. Three bars = reached `/init`; one bar = died in early init; nothing = the
jump failed. Also useful in Hatari screenshots (`tools/hatari-ttp-boot.sh -s`). Kept out of the
loader item because "anything the kernel does after the jump" was out of its scope.
