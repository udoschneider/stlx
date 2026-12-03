---
type: code
band: mvp
depends_on: [first_boot_hatari_natfeats, ttp_kernel_loader, acsi_host_driver]
summary: |
  The fbcon milestone of the Atari ST initiative: kernel text on the ST hi-res screen the loader
  hands over, typed IKBD keys arriving at init through a VT. Settles minimal fbdev vs atafb,
  minimal ACIA driver vs atakeyb, and whether BusyBox is part of it; footprint measured.
---

# ST hi-res framebuffer console and IKBD keyboard

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Initial thought, from the initiative's decision 4

Decision 4 of `backlog/20261203_atari_st_nommu_linux.md`: "Console: ST hi-res framebuffer +
IKBD keyboard is the first milestone's deliverable", with the serial / NatFeats path kept for
everything that dies before the console exists. The three completed items call it "the fbcon
milestone" and left it this starting point:

- The kernel (`vmlinux.bin` 1143 KB at 0x1000) boots through `LINUX.TTP`, mounts an ext2 root
  from ACSI and leaves 2204 KB free before init, `MemAvailable` 1640 KB with the root mounted
  and `rootinit` running (`completed/20261203_acsi_host_driver.md`, footprint table). Slab is
  576 KB, 356 KB of which came with the block layer, so a subsystem's slab is worth measuring
  apart from its image size.
- `atarist_defconfig` has no `VT`, no `INPUT`, no `SYSFS`, no framebuffer. The MMU kernel's
  Atari code does not move unchanged: `atarihw.h` drags in bootinfo and kmap, `ataints.c` needs
  the MMU `ints.c`; the first boot item answered that for interrupts (own dispatch, same irq
  numbers) and deferred atafb / atakeyb to this item.
- The loader hands over the TOS screen base (`screen` in `docs/boot-handoff.md`, TOS
  `_v_bas_ad`, the top 32 KB of RAM) and `config.c` reserves those 32 KB, so TOS's last screen
  stays visible until something draws over it. The Shifter registers ($FFFF8201/03 base,
  $FFFF8260 resolution, $FFFF8240 palette) are not in `asm/atarist.h` yet; the ACIA at $FFFC00
  is not either, but `IRQ_ATARIST_ACIA` (MFP channel 6, GPIP 4) is, and `request_irq` on an MFP
  channel is proven (Timer C).
- On the real Mega STE the kernel is silent today: NatFeats exists only in Hatari. This item is
  the first one whose result a person at the machine can see. The dev server has no path to the
  machine, so, as with the ACSI item, the real-hardware run belongs to the initiative's
  acceptance run and this item's criteria are Hatari's.
- Verified today on the dev server: headless Hatari (`SDL_VIDEODRIVER=dummy`) with
  `--control-socket` accepts `hatari-event keypress|keydown|keyup <scancode|ascii>` from a Unix
  socket the test owns, and rejects a bad event with a usage message; `hconsole.py` in
  `/usr/share/hatari/hconsole/` wraps the same commands. The vault's PiST page notes the socket
  is only served while emulation runs (dead while the debugger is stopped), which is fine here.
  Hatari's `ikbd_cmds` trace shows EmuTOS leaving the IKBD in relative mouse mode.

### What "done" looks like

The kernel's log appears on the ST screen from the moment fbcon takes over (it replays the
printk buffer, so the banner is on the screen too), and a key pressed on the ST keyboard arrives
as a character at a program reading `/dev/tty0`. In Hatari: a headless screenshot
(`tools/hatari-ttp-boot.sh -s`) shows the text, a script fails when it does not; keys injected
through the control socket come back on the NatFeats log, echoed by the init that read them.
Footprint reported the way the first boot and the ACSI item did (image, resident, Slab, free
before init, `MemFree` / `MemAvailable` in init), plus the vt / fbcon / font / fb-core / input
split from `size` on the objects, into this item and the initiative's open question on 4 MB.

### Three things to settle in sparring, not by fiat

**1. Framebuffer driver: port `atafb.c` or write a minimal fbdev.** `drivers/video/fbdev/atafb.c`
is 3474 lines plus `atafb_iplan2p{2,4,8}.c` (877 lines, interleaved-plane blitting for the
colour modes), `atafb_mfb.c` (89 lines, mono) and `c2p`. It covers ST/STE, TT and Falcon
Shifters with mode switching, `fbset` timings, hardware scrolling via the screen base, and the
ST palette; it depends on `atarihw.h` (`ATARIHW_PRESENT`, `shifter_tt`, `st_mfp`), on
`atari_stram_alloc` (the MMU kernel's ST-RAM allocator) and on `CONFIG_ATARI` (MMU-only). The
ST/STE-specific part is the `stste_*` hook set (~250 lines) and `atafb_mfb.c`. A minimal driver
for this item: ST hi-res 640x400x1 only, `FB_VISUAL_MONO10` (1 = black, as TOS shows it), screen
base read from the Shifter registers (which hold what the loader passed) and never changed, no
mode setting, no palette, the generic `cfb_fillrect/copyarea/imageblit` for fbcon, registers
only when $FFFF8260 says hi-res (anything else: no console, log stays on NatFeats). Estimated
150-200 lines. The initiative said colour modes "later if ever", so atafb's mode machinery buys
nothing that was asked for, and its MMU-side dependencies are the known cost; but a minimal
driver is a dead end the day someone wants ST medium resolution on a colour monitor. Rule from
the initiative, applied by the ACSI item: least code that shows text wins, both measured
(image delta, lines owned) before a decision is written.

**2. Keyboard: port `atakeyb.c` + `atakbd.c` or a smaller ACIA-to-keycode driver.**
`arch/m68k/atari/atakeyb.c` (570 lines) owns the IKBD ACIA interrupt: scancode make/break,
mouse packets (0xF8-0xFB headers plus two bytes), absolute mouse and joystick reports, the
power-on self-test handshake, the MIDI ACIA sharing the same MFP channel, `ikbd_write` and the
command helpers for mouse and joystick; it needs `atarihw.h` and `atariints.h`.
`drivers/input/keyboard/atakbd.c` (232 lines) is the input device on top: a 115-entry scancode
to `KEY_*` table (US positions; IKBD scancodes are physical positions, so the table is the same
on a German keyboard, the letters just differ) and `input_report_key`. `CONFIG_VT` selects
`INPUT` anyway, and VT's `keyboard.c` is an input handler, so the input core is a sunk cost of
having a console at all; the choice is only between porting 800 lines with their MMU headers
and writing ~150: ACIA status/data at $FFFC00/$FFFC02, the keycode table (GPLv2, adapted),
mouse and joystick switched off with IKBD commands 0x12 and 0x1A at init so no packets arrive,
packet headers still skipped defensively, the MIDI ACIA drained so it cannot hold the shared
interrupt line, software key repeat from the input core (`EV_REP`). Keymap stays the kernel's
default US table; a German layout is `loadkeys` from user space, a userland concern.
EmuTOS `bios/ikbd.c` is the GPLv2 reference for the protocol; MagiC's for timing only (GPLv3).

**3. Does BusyBox belong in this item?** The initiative's criterion reads "BusyBox shell on the
fbcon", and `backlog/20261203_tos_installer.md` repeats it. The maintainer leans to a separate
item. For separate: this milestone is provable without a shell (text on a screenshot, injected
keys echoed by a small init through the real tty path, so nothing kernel-side is left for the
shell to discover); BusyBox is a userland build question (uClibc-ng, `tools/userbuild.sh`
flags, the libgcc `-u` list, applet selection, a 500 KB+ bFLT whose load and memory behaviour
on no-MMU is its own measurement) with none of this item's hardware; two unrelated failure
domains in one item make the close-out walk muddier. For folding in: the initiative's open
question on 4 MB wants a "usable working set", and a 78 KB `rootinit` is not a working set; a
shell with its memory is, so the 8 MHz / 4 MB decision would be proposed on kernel-side numbers
only. The spar decides; the compromise on the table is: separate item, and this item's 4 MB
proposal is explicitly marked as kernel-side plus the known BusyBox bFLT size from nugget's
build, to be confirmed by the BusyBox item.

### Also to settle: the screen marker thought

`thoughts/20261203_screen_marker_on_real_hardware.md` wants bars inverted into the reserved
screen page from `config_BSP`, from a `late_initcall` and from init, as the real machine's
"how far did it get". With fbcon the second and third bars are superseded (the console shows
the log from its takeover on), but the first one keeps a purpose fbcon cannot serve: a death
between the jump and fbcon's registration (the window where real-hardware-only faults would
hide) shows as one bar instead of a frozen TOS screen. It is also the first thing this item
can draw, which makes it the smoke test for the screenshot check before any fb code exists.
Proposal: fold the early bar into this item and delete the thought with a provenance note.

### Verification design, to be checked in sparring

- **Screenshot check without OCR.** The loader prints its own lines on the TOS text screen
  before the jump, so "not blank" proves nothing. fbcon draws a known font at 8-pixel column
  positions, so a Python script (`-I`) can render an expected string ("Linux version") from the
  kernel's own `lib/fonts/font_8x16.c` data and look for that exact bit pattern in the PNG,
  which is a template match on a 1-bit image, not OCR. Fails on a blank or TOS-only screen.
- **Init must stay alive for the shot and read keys.** Both existing inits power off at once,
  which ends Hatari. A test init: print a line, read `/dev/tty0` until newline with a bounded
  wait, echo what it read to `/dev/console` (nfcon, the log), sleep past the screenshot frame,
  power off. The test drives the socket after seeing init's prompt line in the log.
- **Console ordering.** `console=tty0 console=nfcon`: both get the log, the last one is
  `/dev/console`, so init's echo lands in the log the test greps; keys are read from `/dev/tty0`
  (a `c 4 0` node in the initramfs list and in `tools/mkacsi-image.sh`).
- **Footprint.** Compare at `cpu=16 cache=on` only, as the ACSI item learned. Slab separately
  from image. The 8 MHz ST run is a boot check, not a timing.

### Open questions

- Font: 8x16 gives 80x25 like TOS and reads well on an SM124; 8x8 gives 80x50 and halves the
  scroll work. One font compiled in; which?
- Colour monitor (ST low / medium): refuse (no fb registered, NatFeats only) or support medium
  as a second mode? The answer decides between the two framebuffer options more than size does.
- Scrolling at 8 MHz: fbcon scrolls by `copyarea`, a 30 KB memmove per text line (~20 ms at
  8 MHz). Hardware scrolling via the Shifter base needs 256-byte alignment on the ST and is a
  later optimisation if the boot log takes too long to show; measured, not assumed.
- Mouse: disabled at init, or parsed and dropped? Hatari injects none headless; a real user bumps
  the mouse.
- The Mega STE run: initiative's acceptance run, as for ACSI (confirm).

## References

- `backlog/20261203_atari_st_nommu_linux.md` decision 4, open questions, sections "First boot
  measured", "Loader done, handoff decided", "ACSI root works, the disk's footprint measured".
- `completed/20261203_first_boot_hatari_natfeats.md` (what moved from `arch/m68k/atari/`: nothing),
  `completed/20261203_ttp_kernel_loader.md` (screen base in the handoff),
  `completed/20261203_acsi_host_driver.md` (measure-first decision table, footprint table,
  measurement notes), `docs/boot-handoff.md`.
- `thoughts/20261203_screen_marker_on_real_hardware.md` (overlap, see above),
  `thoughts/20261203_block_layer_slab_footprint.md` (why slab is reported apart).
- Kernel (GPLv2, may be adapted): `drivers/video/fbdev/atafb.c`, `atafb_mfb.c`,
  `arch/m68k/atari/atakeyb.c`, `drivers/input/keyboard/atakbd.c`, `drivers/video/fbdev/core/`,
  `drivers/tty/vt/`, `lib/fonts/`. EmuTOS (GPLv2): `bios/ikbd.c`, `bios/screen.c`. MagiC
  (GPLv3): protocol and timing only.
- Hatari: `--control-socket`, `/usr/share/hatari/hconsole/hconsole.py` (`hatari-event keypress
  <scancode>`), `--trace ikbd_cmds`, `tools/hatari-ttp-boot.sh -s` for the PNG.
- Vault: `<vault_root>/wiki/Atari ST Hardware Hacking.md` (ZKBD, a modern IKBD-side keyboard
  driver, for scancode conventions), `<vault_root>/wiki/PiST (Atari ST IDE).md` (Hatari's
  control socket is served only while emulation runs), `<vault_root>/wiki/Hatari.md`,
  `<vault_root>/wiki/EmuTOS.md`. No vault note on fbcon, atafb or the IKBD protocol itself.
- `project/lessons.md` § "Do not time hardware with udelay()" (ACIA and IKBD waits, if any,
  count register reads).
