---
type: code
priority: Must Have
band: mvp
depends_on: [first_boot_hatari_natfeats, ttp_kernel_loader, acsi_host_driver]
---

# ST hi-res framebuffer console and IKBD keyboard

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |
| Backlog | 2026-12-03 |
| Active  | 2026-12-03 |
| Completed | 2026-12-03 |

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

`thoughts/20261203_screen_marker_on_real_hardware.md` (pruned) wants bars inverted into the reserved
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
- `thoughts/20261203_screen_marker_on_real_hardware.md` (pruned) (overlap, see above),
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

## 2026-12-03: Socratic and adversarial rounds

Four Socratic questions, four adversarial challenges, maintainer's answers recorded as decisions.

**Socratic.**

1. *Colour monitor.* First answer: ST medium (640x200x2) as a second text mode now. Pushed back:
   it reverses the initiative's recorded scope and doubles the framebuffer half (interleaved
   planes need atafb's `iplan2p2` routines, a palette, the 8x8 font, a second Hatari
   configuration with its own screenshot). Settled: **mono is this item; medium resolution is
   its own item once mono works; the driver is shaped for it** (a mode table with one entry,
   blitter ops per visual, a palette hook, 8x8 and 8x16 both compiled in so fbcon picks 8x16 at
   640x400 and 8x8 at 640x200). The initiative gets a dated section at promotion revising
   "colour modes later if ever" to "medium-resolution text console, follow-up item".
2. *Where the item ends.* **Hatari closes it.** The Mega STE run stays in the initiative's
   acceptance run, as for ACSI; the dev server cannot reach the machine.
3. *Keymap.* **US keymap is fine**; the German layout is `loadkeys` from user space later.
4. (Folded into 1.) Fonts: both 8x8 and 8x16 compiled in, 6 KB of data.

**Adversarial.**

1. *BusyBox.* Separate item, agreed on both sides; but step 5 of the work plan ("propose the
   8 MHz / 4 MB decision") overreached: a kernel with fbcon and a 78 KB `rootinit` is not the
   "usable working set" the initiative's open question asks about. **Accepted:** this item
   reports the kernel-side numbers; the decision is proposed only if they alone settle it,
   otherwise explicitly deferred to the BusyBox item, with nugget's BusyBox bFLT size as a
   labelled estimate. **Accepted:** a `busybox_userland` thought is seeded at promotion, because
   `backlog/20261203_tos_installer.md` already requires "the BusyBox shell" and the dependency
   must be real.
2. *Measuring atafb.* "Both measured like SCSI-vs-block" is not available: atafb does not
   compile in the no-MMU tree, so measuring it as a no-MMU build means porting it, which is the
   decision made by the cost of measuring. **Accepted:** `atafb.o` is built under the MMU
   `atari_defconfig` with the same compiler in a scratch output directory for its text/data
   size (**caveat recorded: an MMU-build number, same compiler and flags, not identical**), its
   owned lines are counted (3474 plus `iplan2p2` plus a shim for the MMU-only headers); VT +
   fbcon + fb core + fonts + input are measured as no-MMU config deltas because they are the
   same under both options and dwarf the driver choice; the minimal driver is measured once
   written. Decision rule: image bytes and lines owned, both in the item.
3. *Verification.* The keyboard criterion (keys echoed by init to the log) and the screenshot
   criterion (banner visible) prove more joined than apart. **Accepted test shape:** one script
   in `tools/` with distinct exit codes; the init prints a prompt, the script injects a known
   string plus Enter over the control socket, init echoes the line to the NatFeats log, the
   screenshot is triggered over the socket when the echo appears (a `hatari-shortcut` command,
   to be verified headless like the key events) and must contain the banner's glyph pattern and
   the typed string's (the VT echoes typed characters itself). Negatives: a mouse button event
   after the driver disabled the mouse yields no key; a run without `console=tty0` fails the
   screenshot check, since the TOS text left on the screen is not blank. The glyph check is a
   Python helper (`-I`) rendering the string from the kernel's own font data, no OCR.
4. *Screen marker.* **Fold in the first bar only**: `config_BSP` inverts the top 16 scan lines of
   the reserved screen after reading the handoff (1280 bytes, one line), which on the real
   machine separates "jump failed" from "died before fbcon took over" and in Hatari is the first
   non-blank thing the screenshot check is tested against. Bars two and three are superseded by
   fbcon replaying the log buffer at takeover. `thoughts/20261203_screen_marker_on_real_hardware.md` (pruned)
   is fully harvested and is deleted at promotion with a provenance note here.

**Raised by the maintainer, answered.**

- *Reuse the TOS Line-A routines (ROM, no RAM cost)?* **Rejected.** The kernel loads at 0x1000
  and owns everything above it, where TOS keeps its BSS, the Line-A variable block and the VDI
  font headers that TEXTBLT reads; the ROM code survives, its data does not. Keeping it alive
  would reserve tens of KB of TOS low RAM, more than the mono blitting code (about 2 KB), and
  Line-A is not reentrant (no printk from interrupt context) and differs between TOS 1.04, 2.06
  and EmuTOS, which breaks "Hatari closes it". The ROM 8x16 system font is data in VDI form
  layout and would have to be converted into RAM, so it saves nothing over `font_8x16.c`.
- *Hand-optimised VDI routines in MagiC for the framebuffer?* Kept as a performance seed, not
  for this item: if fbcon's generic blitting and `copyarea` scrolling are too slow at 8 MHz,
  EmuTOS's VDI (`vdi/`, GPLv2) is adaptable and MagiC's (`build/magicmac/src/kernel/vdi`,
  GPLv3) is readable for technique only. The scroll cost is measured in this item and written
  down; optimising it is not in scope.

## 2026-12-03: Subagent stance review

Three fresh-context reviewers, each given only this file, at most 250 words, both priority-extreme
bundles represented (future-self from the Must Have bundle; domain canonicality and cost owner
from the Should / Nice to Have bundle).

### Domain canonicality (Linux/m68k, ST hardware)

Critique, most important first, each checked against the tree before the response:

1. "it replays the printk buffer, so the banner is on the screen too" is the wrong mechanism:
   `CON_PRINTBUFFER` replay happens when `con_init` registers the VT console (console_initcall,
   onto dummycon) and lands in the VC's screen buffer; fbcon's takeover redraws that 80x25
   buffer. "Linux version" has scrolled off by then. Match init's prompt and the typed string.
2. "fbcon scrolls by `copyarea`" is outdated: since 5.17 `fb_scrollmode()` is `SCROLL_REDRAW`
   unless `CONFIG_FRAMEBUFFER_CONSOLE_LEGACY_ACCELERATION=y` and the driver sets
   `FBINFO_HWACCEL_COPYAREA` / `FBINFO_READS_FAST`. Redraw re-blits every changed cell through
   the generic imageblit, whose 1-bpp path is the per-4-pixel `fb_bitmap4x_imageblit`, so a
   scrolled line costs seconds at 8 MHz, not 20 ms. The 20 ms figure is `atafb_mfb.c`'s
   byte-aligned memmove, which "the generic `cfb_*`" plan discards. Keep those 89 lines.
3. "the MIDI ACIA drained" is incomplete: both ACIAs pull GPIP 4 low (level), the MFP sees edges
   (AER bit 4 must stay 0), so the handler must loop until neither ACIA has its IRQ bit set
   (atakeyb's `repeat:`), else a byte arriving mid-handler silences the keyboard for good.
4. With TOS's joystick event reporting on, mouse buttons come back as 0xFE/0xFF joystick
   packets; 0x1A is what makes the negative test valid, say so.
5. "Hardware scrolling via the Shifter base" is fbdev ypan and needs `yres_virtual > yres`, more
   than the reserved 32 KB. Dead.
6. "no palette": MONO polarity is palette register 0 bit 0 ($FFFF8240), inherited from TOS.
   Write it.
7. Unmentioned: `register_framebuffer` kmallocs an 8 KB pixmap; consolemap / unimap and
   `defkeymap` tables; `DUMMY_CONSOLE_COLUMNS/ROWS` must be 80x25 or the takeover resizes;
   knobs `CONSOLE_TRANSLATIONS`, `VT_HW_CONSOLE_BINDING`, `FB_DEVICE`; the 5 Hz cursor blink.

Response: **accepted, all seven; 1 and 2 are load-bearing.** (1) The screenshot check matches
init's prompt line and the typed string, not the banner; the banner stays a NatFeats-log
criterion. (2) Verified in `fbcon.c`: with legacy acceleration on, `SCROLL_MOVE` is chosen when
`FBINFO_READS_FAST` is set or `FBINFO_HWACCEL_COPYAREA` is set without `HWACCEL_IMAGEBLIT`. The
driver therefore ships its own three ops for 1 bpp (fillrect and copyarea adapted from
`atafb_mfb.c`, GPLv2, 89 lines; an imageblit for byte-aligned 8-pixel-wide glyphs, 16 byte
stores per glyph) and sets those flags; "generic `cfb_*`" is withdrawn. (3) The handler loops on
both ACIA status registers; AER bit 4 stays 0. (4) 0x12 and 0x1A at init, both named in the
negative test. (5) Dropped. (6) Palette register 0 is written and the visual declared to match:
`fb.h` defines `MONO01` as 1 = black and `MONO10` as 1 = white, atafb declares `MONO10` for
`ST_HIGH`, so the pair is checked on the first screenshot rather than assumed. (7) The driver
supplies a small static pixmap (fbcon needs at most one text row of glyphs, 1280 bytes), the
knobs go into the config step, the cursor timer is listed under costs.

### Cost owner (RAM, 8 MHz CPU, image, maintainer time)

Critique: (1) VT + fbcon + input "dwarf the driver choice" yet the spar is all about the driver;
`CONSOLE_TRANSLATIONS`, `VT_HW_CONSOLE_BINDING`, `MAX_NR_CONSOLES`, default keymaps,
`selection.c` are never trimmed, so a config delta measures the wrong number. (2) "The 8 MHz run
is a boot check, not a timing" excludes the cost a person at the machine sees: with
`console=tty0` every printk draws synchronously under `console_lock`. Measure it. (3) The 5 Hz
cursor blink and `EV_REP` soft repeat are periodic CPU on top of the tick; not listed. (4) "8x8
and 8x16 both compiled in", "a mode table with one entry, blitter ops per visual, a palette hook"
is speculative generality for a deferred item; delete. (5) The `atafb.o` MMU-build number is
labelled "not identical" by the plan itself and lines already decide; drop it. (6) The PNG glyph
matcher is sizeable tooling; have init read `/dev/fb0` and report bits over nfcon instead.

Response: (1) **accepted**: the config step turns `CONSOLE_TRANSLATIONS` and `FB_DEVICE` off,
leaves `VT_HW_CONSOLE_BINDING` (selected by fbcon) and `selection.c` (part of VT) as the
measured cost, and reports `defkeymap.o` and the consolemap objects in the `size` split so the
knobs are decided on numbers. (2) **accepted**: boot to init is timed in frames with and without
`console=tty0` at 16 MHz (`cpu=16 cache=on`) and on the 8 MHz ST; the added frames are the
console's cost and go into the item. (3) **accepted** as a listed cost; measured in the Hatari
profile only if it shows there. (4) **partially**: the 8x8 font is dropped (the medium item adds
it; 8x16 at 640x400 is TOS's 80x25); "shaped for medium" stays because the maintainer asked for
it and means not baking 640x400 and 1 bpp into the ops and keeping them a table, which is
structure, not code. (5) **partially**: lines decide (4351 against a few hundred) and the item
says so; the 45-second `atafb.o` number is still recorded, for the record of the road not
taken, under its caveat. (6) **rejected**: the screenshot is what the maintainer asked to see
and the typed string on it is the VT's echo, which `/dev/fb0` read-back would not test
differently while adding `FB_DEVICE` for the test's sake; the matcher is some 60 lines of
Python.

### Future-self in six months

Critique: (1) the framebuffer decision is in two states: "shaped for it" only makes sense for
the minimal driver, yet the atafb port reads as still live. (2) "Open questions" is stale
against the sparring section (font, Mega STE run, mouse) and nobody says so. (3) Unexplained
references: "nugget", "as the ACSI item learned", "the initiative's open question on 4 MB".
(4) Numbers without a source: "~20 ms", "about 2 KB", "tens of KB", "6 KB", "150-200 lines".
(5) No owner or decide-by: the `hatari-shortcut` verification gates the test shape; "too slow
at 8 MHz" has no threshold. (6) "deleted at promotion with a provenance note here" promises text
that does not exist; the fold-in rationale (why 16 scan lines, why `config_BSP`) is partial.

Response: **accepted, all six.** (1) **Decision: the minimal driver.** The atafb port is dead on
lines owned (4351 plus a header shim against a few hundred) and on the MMU-only dependencies;
its object size is recorded for the record only. (2) Status of the open questions, superseding
the list in the initial thought: font, 8x16 only; colour monitor, mono only, medium is its own
item; scrolling, `SCROLL_MOVE` with the driver's copyarea, cost measured, threshold below; mouse,
disabled at init with 0x12 plus 0x1A; Mega STE run, initiative's acceptance run. (3) nugget is
nugget-linux, the Mac Plus no-MMU Linux this project's build is forked from; `cpu=16 cache=on`
matters because EmuTOS leaves the Mega STE at 8 MHz, so emulated-time numbers without it are
8 MHz numbers; the 4 MB open question is the initiative's "does ACSI root + fbcon + MFP fit 4 MB
with a usable working set", which decides whether the 8 MHz / 4 MB STFM is a full target.
(4) 20 ms: 30 KB moved as longwords by `move.l (a0)+,(a1)+` at 20 cycles per 4 bytes is 154k
cycles, 19 ms at 8 MHz; "about 2 KB" and "150-200 lines" are estimates for the driver, replaced
by `size` and `wc -l` in the item; "tens of KB" is TOS's `_membot` (around 40 KB on TOS 1.04,
less on EmuTOS); the font is 4 KB for 8x16. (5) The socket screenshot was verified headless
today (`hatari-shortcut screenshot` wrote a 640x436 RGB PNG into `--screenshot-dir`; the extra
36 rows are Hatari's status bar, `--statusbar off` or a crop in the matcher). Scroll threshold:
if `console=tty0` adds more than 5 s of emulated time to the boot to init on the 8 MHz ST,
scroll performance becomes a follow-up thought; otherwise the number is recorded and nothing
else happens. (6) The provenance note is the fold-in text in this section: 16 scan lines because
that is one text row of the 8x16 font, 1280 bytes; `config_BSP` because it is the first C code
with the handoff's `screen` field in hand, `head.S` knows only `ram_end`.

End-of-round vault check: no hub page proposed; the connection drawn (atafb, EmuTOS VDI,
MagiC VDI, Hatari's socket) is project-specific and crosses one vault note (PiST).

## 2026-12-03: Promoted to backlog

Promoted as `type: code`, Must Have, `band: mvp` after the Socratic and adversarial rounds and
the three-stance review above; the maintainer confirmed the criteria and exclusions below as
written. Re-sweep with implementation tokens (ACIA, GPIP, copyarea, imageblit, defkeymap, pixmap,
tty0, control socket) found nothing beyond the ACSI item's GPIP 5 handling and
`thoughts/20261203_acsi_interrupt_wait.md`, which share the MFP interrupt pattern the keyboard
handler uses (edge-triggered MFP over a level line: loop until the source is quiet).

Done at this promotion:

- `thoughts/20261203_screen_marker_on_real_hardware.md` (pruned) deleted as fully harvested (the early bar
  is this item's step 0, bars two and three are superseded by fbcon; rationale in the stance
  review section above). Its origin is `completed/20261203_ttp_kernel_loader.md`, spawn-outs.
- `thoughts/20261203_busybox_userland.md` seeded: the shell is its own item, depends on this one.
- `thoughts/20261203_st_medium_res_console.md` seeded: ST medium resolution text console on a
  colour monitor, once mono works; this item's driver is shaped for it.
- The initiative gets a dated section: the colour-mode scope revision, BusyBox and medium
  resolution as items, and the pointer to this item for the 4 MB open question.

Work plan, in order, after activation: (1) the config step: `VT`, `VT_CONSOLE`, `FB_CORE` /
`FB`, `FRAMEBUFFER_CONSOLE` with `LEGACY_ACCELERATION`, `FONT_8x16`, `INPUT` + `INPUT_KEYBOARD`,
`CONSOLE_TRANSLATIONS` and `FB_DEVICE` off, measured as config deltas; `atafb.o` built under
`atari_defconfig` in a scratch directory for the record; (2) the early bar in `config_BSP` and the
screenshot matcher tested against it; (3) the fbdev driver (`drivers/video/fbdev/atarist_fb.c`
or under the platform directory): Shifter base and resolution registers, palette 0 written, 1-bpp
fillrect / copyarea adapted from `atafb_mfb.c` plus a byte-aligned glyph imageblit, static pixmap,
`FBINFO_HWACCEL_COPYAREA | FBINFO_READS_FAST`, registers only in hi-res; `console=tty0` in the
boot scripts; prompt and typed text on the screenshot; (4) the IKBD input driver on
`IRQ_ATARIST_ACIA`: ACIA registers into `asm/atarist.h`, 0x12 and 0x1A at init, loop on both
ACIAs, atakbd's keycode table, `EV_REP`; the test init reading `/dev/tty0`; keys over the control
socket; (5) footprint, `size` split, boot-to-init frames with and without `tty0` at 16 and 8 MHz,
into this item and the initiative; (6) `tools/fbcon-test.sh` (name free) wiring the whole check.
Commit as you go; export the kernel patches with each kernel change.

## 2026-12-03: Promoted to active

Acceptance criteria and out-of-scope list reaffirmed unchanged by the maintainer at activation
(two questions, both answered "accurate"). Starting point: the ACSI-root kernel of patch 0005
(`vmlinux.bin` 1143 KB, 2204 KB free before init, `atarist_defconfig` without `VT`, `INPUT`,
`SYSFS` or any framebuffer), booted through `LINUX.TTP` by `tools/hatari-ttp-boot.sh`; headless
Hatari's control socket verified today for key events and the socket-triggered screenshot. Work
follows the plan in the promotion section: config deltas and the `atafb.o` record first, then the
early bar and the matcher, the fbdev driver with its own 1-bpp ops, the IKBD input driver and the
test init, the footprint and timing numbers, and the `tools/` script.

## 2026-12-03: Close-out

Acceptance criteria walked with a fresh run of `tools/fbcon-test.sh -d build/fbcon-closeout` on
repo commit `f7eb083` (kernel patch 0006, `build/linux` commit `5432afb97`); all four runs passed.

1. Screenshot with coninit's prompt and the typed string on the 16 MHz Mega STE, glyph-matched;
   the same check fails without `console=tty0`: **verified**, run 1 finds `atarist_kbd: IKBD
   keyboard`, `stlx coninit: console test, type a line` and `hello stlx`; run 4 (no `console=tty0`)
   lacks the kernel line.
2. Keys arrive at init from `/dev/tty0` and are echoed to the NatFeats log, a mouse button
   produces no character, also on the stock ST: **verified**, `read "hello stlx"` on both (and on
   the Mega STE at 8 MHz), the right button pressed before typing changed nothing; three repeats
   at 16 MHz clean.
3. The early marker bar on a kernel booted without `console=tty0`: **verified**, screenshot at
   `trap_init`, top 16 scan lines 80 % dark, the rest 3 %.
4. Footprint, `size` split, boot-to-init with and without `console=tty0` at 16 and 8 MHz, the
   driver decisions with sizes and the `atafb.o` caveat, the 4 MB decision: **verified**, in the
   "Decisions" and "Results" sections and the initiative's two dated sections; the decision was
   proposed on the kernel-side numbers (RAM is not the limit, the tick is) and accepted by the
   maintainer with nugget's HZ=25 and no-clocksource levers recorded.
5. One script with distinct exit codes: **verified**, `tools/fbcon-test.sh`, exit codes 1-7 in
   its header, exit 0 on the fresh run.

Out of scope, confirmed not drifted into: medium resolution (the mode table has one entry),
BusyBox or any shell (coninit only), German keymap, mouse and joystick (switched off), scroll
performance (1 s measured, under the 5 s threshold, nothing done), the real Mega STE run,
`/dev/fb0` and sysfs, the MFP serial console. The older checks (`tools/hatari-boot.sh`,
`tools/hatari-ttp-boot.sh` default and `-A`, `tools/acsi-root-test.sh -o "cpu=16 cache=on"`)
exit 0 on the console kernel.

**Intervention level: none.** The maintainer answered the two activation questions, confirmed the
close-out and the 4 MB proposal, and asked the question that found nugget's levers; the detours
(the silenced keyboard, the 8 ms handler, the tick, Hatari's event pacing and screenshot
directories, the loadbin screen check) were found and fixed from the register ring, Hatari's
traces and the logs. Recorded in `project/instrumentation/closeouts.csv`.

**Spawn-outs** (written with the results, before this move):

- `project/lessons.md` § "An edge-triggered MFP over a level line", § "Keep an MFP handler to
  microseconds", § "Measure a subsystem's size with a driver configured in" and § "Hatari's control
  socket".
- `thoughts/20261203_tick_and_wakeup_cost.md` (the tick at 4-6 ms, the 60k-cycle wakeup, nugget's
  HZ=25 and jiffies timekeeping as the levers); `thoughts/20261203_hz25_alternate_timer_c_ticks.md`
  has its evidence now.
- The initiative (`backlog/20261203_atari_st_nommu_linux.md`): the console's footprint and the
  accepted 8 MHz / 4 MB decision. Operational knowledge is in `README.md` ("The console on the
  machine"), `docs/boot-handoff.md` and the script headers; no `project/reference/` doc.

## Acceptance criteria

- In headless Hatari (Mega STE, `cpu=16 cache=on`, 4 MB, mono) booted through `LINUX.TTP` with
  `console=tty0 console=nfcon`, a screenshot triggered over the control socket after init's
  prompt appears in the NatFeats log shows that prompt line and a string typed through the
  control socket, verified by matching the kernel's own 8x16 font glyphs in the PNG (no OCR).
  The same check fails on a run without `console=tty0`.
- Keys injected as IKBD scancodes arrive at init as characters read from `/dev/tty0` and are
  echoed to the NatFeats log; a mouse button event injected after boot produces no character.
  Both also pass on the stock ST configuration (`-m st -c 8`).
- A kernel booted without `console=tty0` shows the inverted 16-line bar at the top of the TOS
  screen on its screenshot (the early marker from `config_BSP`).
- Footprint reported in this item and in the initiative's open question as the first boot and
  the ACSI item did (image, resident, Slab, free before init, `MemFree` / `MemAvailable` in init
  with the ACSI root mounted), plus the vt / fbcon / font / fb-core / input / driver split from
  `size`, plus boot-to-init frames with and without `console=tty0` at 16 and 8 MHz; the 4 MB
  decision is proposed only if those numbers alone settle it, otherwise explicitly deferred to
  the BusyBox item. The driver decisions (minimal fbdev, ACIA input driver) are recorded with
  image bytes and lines owned, the `atafb.o` number under its MMU-build caveat.
- One script in `tools/` runs the three checks above with distinct exit codes, failing on a
  blank or TOS-only screen, a missing echo, or a stray character from the mouse event.

## Out of scope

- ST medium and low resolution, colour monitors: `thoughts/20261203_st_medium_res_console.md`
  (the driver is shaped for it, nothing more).
- BusyBox or any shell: `thoughts/20261203_busybox_userland.md`. German keymap (`loadkeys`).
- Mouse and joystick as input devices (switched off at init).
- Scroll performance beyond measuring it; a follow-up thought only if `console=tty0` adds more
  than 5 s of emulated time to the boot to init on the 8 MHz ST.
- The real Mega STE run: the initiative's acceptance run
  (`backlog/20261203_atari_st_nommu_linux.md`, open questions).
- `/dev/fb0` (`FB_DEVICE`), sysfs, the MFP serial console.

## 2026-12-03: Decisions: minimal fbdev with its own blitters, FIFO-and-tasklet keyboard

Measured before and while writing the drivers (`tools/kbuild.sh` into scratch output directories,
43 s a build; baseline `vmlinux.bin` 1,169,796 bytes, the ACSI kernel):

| Configuration | `vmlinux.bin` | Delta |
| --- | --- | --- |
| + `VT`, `VT_CONSOLE`, `INPUT`, `INPUT_KEYBOARD`, no `CONSOLE_TRANSLATIONS`, no fb | 1,282,012 | +110 KB (VT, input core, `defkeymap`, tty growth) |
| the same + `FB`, `FRAMEBUFFER_CONSOLE` (legacy acceleration), `FONT_8x16`, no `FB_DEVICE`, **no driver** | 1,283,012 | +1 KB: meaningless, see below |
| the same + `atarist_fb` + `atarist_kbd` (the item's kernel) | 1,332,972 | **+159 KB** over the baseline; the framebuffer side is 51 KB of it |

The second row is a measurement trap worth recording: with `LD_DEAD_CODE_DATA_ELIMINATION` on,
nothing calls `register_framebuffer` when no driver is configured, so the linker drops fbcon,
the fb core and the font. A subsystem's cost can only be measured with a driver in.

**Framebuffer: the minimal driver**, `drivers/video/fbdev/atarist_fb.c`, 300 lines. For the record
of the road not taken: `atafb.o` built from the vanilla base tree under the MMU `atari_defconfig`
is 15,738 bytes of text and 4,320 of data, plus `atafb_iplan2p2/4/8.o` 1,636 / 1,906 / 2,584 and
`atafb_mfb.o` 940, against 2,075 text + 1,280 bss (the static pixmap) for `atarist_fb.o`; it owns
3474 + 877 + 89 lines plus a shim for `atarihw.h`, `atari_stram` and `ATARIHW_PRESENT`. **Caveat,
larger than planned:** the uClinux gcc cannot compile the MMU kernel at all (`arch/m68k/include/
asm/pgtable.h` selects the no-MMU headers on the compiler's `__uClinux__` define), so the atafb
number comes from the container's Debian `m68k-linux-gnu-gcc` at `-Os`, a different compiler.
Lines decided it before the number did.

The driver is shaped as the spar asked: a mode table keyed by the Shifter resolution register
with one entry (hi-res: `fb_var`, `fb_fix`, `fb_ops`), a visual and blitter set per entry, the
palette left to the entry (palette 0 stays TOS's: in Hatari 0xfff on the STE, 0x77f on the ST,
black text on white either way), the screen base read from the Shifter registers (the low byte
only on an STE or Mega STE, per the `_MCH` cookie). It registers only in hi-res; on a colour
monitor the log stays on NatFeats. Three own blitters because fbcon since 5.17 redraws every
cell on a scroll unless the driver sets `FBINFO_HWACCEL_COPYAREA` (with legacy acceleration
compiled in) and the generic 1-bpp imageblit works four pixels at a time: fill and copy follow
`atafb_mfb.c`, a glyph is 16 byte stores, a scroll one `memmove` of 30 KB. A 1280-byte static
pixmap replaces fbcon's 8 KB `kmalloc`. Verified in `fbcon.c`: with `FBINFO_READS_FAST` set the
scroll mode is `SCROLL_MOVE`.

**Keyboard: an input driver of 240 lines**, `drivers/input/keyboard/atarist_kbd.c`, with
atakbd's keycode table (GPLv2, US positions) and nothing of `atakeyb.c`: mouse and joystick are
switched off at init (IKBD 0x12 and 0x1a; Hatari's `ikbd_cmds` trace shows both arriving), packet
headers 0xf6-0xff are still skipped with their payload, the MIDI ACIA is drained, and the handler
loops until neither ACIA's IRQ bit is set, reading the data register whenever IRQ is set (after an
overrun `RDRF` is already gone from the status while the line stays low). The input core is a
sunk cost of `VT` (which selects `INPUT`): 22 KB of text for `input.o` and its helpers.

**What the keyboard taught, measured with a ring buffer of register reads and Hatari's ACIA
trace, in the order found:**

1. *A byte left unread with the line low silences the keyboard for good.* First version: the
   loop exited on `!RDRF`; after an overrun Hatari's ACIA shows `OVRN` without `RDRF` and keeps
   IRQ asserted; the MFP sees edges, so no interrupt ever came again. Fixed by draining on IRQ.
2. *Delivering one key to the VT costs 7-8 ms at 16 MHz, inside the interrupt handler.* The
   byte itself is read within 0.2 ms; `input_sync` then runs `kbd_keycode` to `put_queue`, whose
   `tty_flip_buffer_push` and `schedule_console_callback` each wake an idle kworker, and a wakeup
   costs this kernel about 60k cycles (the scheduler's 64-bit arithmetic on a 68000; bisected
   with timestamps in `keyboard.c`, 1 count of MFP Timer C = 81 µs). With the CPU at level 6 for
   those 8 ms, the release code (1.3 ms behind the make) sat in the ACIA's one-byte buffer and the
   next byte overran it. Fixed by the FIFO-and-tasklet split: the handler is now microseconds.
3. *Any interrupts-off stretch longer than 1.3 ms loses a byte if two arrive back to back*, and
   the kernel has them: the tick is 4.3-6.2 ms at 16 MHz (measured in Timer C counts, 73-77 at
   the peak), a context switch 1-3 ms (the interrupted PC at an overrun was `finish_task_switch`),
   a printk flush to the screen longer. A variant that ran the tick at CPU level 5 with every MFP
   channel but the ACIA masked worked mechanically (level 5 counts as "interrupts disabled" to
   `arch_irqs_disabled_flags()`, which `irq_work_tick`'s `BUG_ON` checks) but is a hack around
   the wrong thing and was removed. The honest statement: a 7812-baud device with a one-byte
   buffer cannot be served loss-free by this kernel when bytes come 1.3 ms apart. Keys from a hand
   are tens of milliseconds apart; a lost byte can only come from a close rollover or an IKBD
   packet (all switched off), and it now releases every key so none stays down and repeating.
4. *Hatari's `keypress` is the 1.3 ms case.* It presses and releases in one go, which no hand
   does. The test driver presses, holds and releases (`keydown`, 50 ms, `keyup`), with
   fast-forward switched off over the socket while typing: Hatari polls the socket on a host
   timer, so at fast-forward any hold stretches to hundreds of machine milliseconds and the kernel
   repeats the key (which also proved `EV_REP` works).

**Cost of the tick, recorded for the initiative:** 4.3-6.2 ms per 20 ms tick at 16 MHz is a fifth
to a third of the CPU; at 8 MHz it is 9-12 ms, half the machine. The first boot item measured
165k cycles before its 64-bit helper fixes and never re-profiled; this is the number after them,
about 70-100k cycles. Hatari's profiler works for this: `profile on` and `profile cycles N` /
`profile addresses` from breakpoint scripts (`profile save` writes no data lines in Hatari 2.6.1,
and a `hatari-debug` command over the control socket resets the buffer without processing it).

## 2026-12-03: Results

Verified with `tools/fbcon-test.sh` on kernel patch 0006 (`build/linux` commit `5432afb97`) and
repo commit `8da5700`; the older checks (`tools/hatari-boot.sh`, `tools/hatari-ttp-boot.sh` from
the GEMDOS drive and with `-A`, `tools/acsi-root-test.sh -o "cpu=16 cache=on"`) still exit 0.

| Run | Result |
| --- | --- |
| Mega STE, `cpu=16 cache=on`, `console=tty0 console=nfcon`, keys over the control socket | `stlx coninit: read "hello stlx"`; screenshot decodes 25 rows, with `atarist_kbd: IKBD keyboard`, `stlx coninit: console test, type a line` and `hello stlx` on it; the mouse button produced nothing |
| stock ST, 8 MHz (`-m st -c 8`) | the same, same screen content |
| Mega STE at EmuTOS's 8 MHz | the same |
| without `console=tty0`, screenshot at `trap_init` | top 16 scan lines 80 % dark, the rest 3 %: the early marker bar |
| without `console=tty0`, interactive | `hello stlx` read; the screenshot shows coninit's text but **not** the kernel line: the check discriminates |
| three repeats at 16 MHz | three times `read "hello stlx"`, no byte lost |

**Time to init** (`/proc/uptime` read by coninit, machine time): Mega STE 16 MHz 7.79 s with
`console=tty0`, 6.91 s without (**+0.88 s** for drawing the boot log, well under the 5 s that
would have made scroll performance a follow-up); Mega STE 8 MHz 12.79 / 11.76 s; ST 8 MHz
12.68 / 11.48 s. The first boot item's "4-7 s" was an 8 MHz number for a smaller kernel.

**Footprint on the Mega STE 4 MB configuration** at `cpu=16 cache=on` (ACSI item's numbers in
brackets, from `completed/20261203_acsi_host_driver.md`):

| Measure | Value |
| --- | --- |
| `vmlinux.bin` (text + data) | 1,332,972 bytes, 1302 KB (1,169,796, 1143 KB): **+159 KB** |
| `size vmlinux` | text 1,112,468, data 217,836, bss 41,701 (974,922 / 187,950 / 30,253) |
| of which VT (`drivers/tty/vt/*.o`) | text 46,203, data 9,602 (`defkeymap` 8,873), bss 2,608 |
| fbcon + fb core (`drivers/video/fbdev/core/*.o`) | text 36,617, bss 7,380 (`fbcon.o` 19,449 text) |
| font 8x16 + `fonts.o` | text 5,599 |
| input core | text 22,216, data 760 |
| `atarist_fb.o` / `atarist_kbd.o` | text 2,075 + bss 1,280 / text 851 |
| resident after load, with bss | 1344 KB (1173 KB); init sections 72 KB (68 KB) |
| RAM seen by the kernel (`MemTotal`) | 2636 KB (2876 KB) |
| free before `/init` (`late_initcall_sync`) | 2012 KB from the GEMDOS drive, 1992 KB with the ACSI root (2204 KB) |
| `Slab` in init / in rootinit with the root mounted | 604 KB / 624 KB (576 KB): **+28 KB** |
| `MemFree` / `MemAvailable` in init, no root | 2024 KB / 1724 KB |
| `MemFree` / `MemAvailable` in rootinit, root mounted | 1740 KB / **1440 KB** (1952 / 1640 KB) |
| 1 MB sequential read from the root partition | 379 KB/s (396 KB/s) |

So the console costs about 160 KB of image and 30 KB of slab, 200 KB of `MemAvailable` all
told; 1.4 MB stay available with the root mounted and a libc program running, before any shell.

**Found on the way, beyond the keyboard's four lessons above:**

1. *Hatari's control socket works headless* for key events (`hatari-event keydown|keyup|keypress
   <ascii|scancode>`, `rightdown`/`rightup`/`doubleclick`), options (`hatari-option --fast-forward
   off`), shortcuts (`hatari-shortcut screenshot`, the PNG lands in `--screenshot-dir`) and
   debugger commands (`hatari-debug ...`, which enter the debugger). Each run needs its own
   screenshot directory, or parallel runs take each other's `grab*.png`.
2. *fbcon's screen is the last 25 rows, not the boot log.* `CON_PRINTBUFFER` replays into the
   VC at `con_init`, long before the framebuffer exists; the banner has scrolled off. The glyph
   check matches a late kernel line and the init's text.
3. *fbcon takes over whatever `console=` says*, because the VT exists; without `console=tty0`
   only the kernel's lines are missing from the screen, user space's are there. The bar is
   therefore photographed at `trap_init` with a pc breakpoint from `System.map`; a memory-value
   condition (`($3f8000).l = ...`) makes Hatari crawl and is parsed only after RAM is configured.
4. *The glyph matcher needs the printable code first*: the space glyph is also the NUL glyph.
5. *The screen lies outside the kernel's RAM on the loadbin path.* Without a handoff
   `CONFIG_RAMSIZE` ends below the TOS screen, and the driver's first "is the screen in RAM"
   check (against `_ramend`) refused it; `tools/hatari-boot.sh` still exited 0 because it checks
   the banner, not the console. The check is against the 24-bit address space now.

Commits: `df15924` kernel (patch 0006), `3b849c9` test tooling and coninit, `8da5700` the loadbin fix.
