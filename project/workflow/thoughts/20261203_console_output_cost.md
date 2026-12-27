---
type: code
band: v1.0
summary: |
  A text console driver (patch 0017) that scrolls with the Shifter's base replaced fbcon: 40 lines
  of dmesg take 1.8 s at 16 MHz and 4.2 s at 8 MHz in Hatari, from 14.1 s and 36.1 s. Open: a look
  at the Mega STE for flicker, then skipping lines nobody can read; the tick is its own thought.
---

# Console output costs 0.34 s per line: fbcon's scroll path on the ST framebuffer

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Seeded from the BusyBox item's profile

`completed/20261204_busybox_userland.md` measured, with `/proc/stat` brackets and Hatari's profiler
(`profile on` at `ksys_sync`, `profile cycles` at `sys_chdir`, aggregated per `System.map`
symbol), eight 78-character `echo` lines written by hush to `/dev/tty0` on the Mega STE at
16 MHz: **2.74 s, 43.8M cycles, 0.34 s per line**; `ls -l /` (eleven lines) costs 3.8 s of
drawing on top of its own work; at 8 MHz everything doubles. The console item's "+0.88 s for
drawing the boot log" (`completed/20261203_fbcon_st_console.md`) was not a drawing number: the
VT replays the printk buffer into its 80x25 cell buffer at `con_init`, long before fbcon exists,
and fbcon draws those 25 rows once at takeover, so only the last few boot lines were ever drawn
live. This is the first live number, and it is forty times the old one.

Where the 43.8M cycles went (per function, cycles, share):

| Part | Cycles | Share | What |
| --- | --- | --- | --- |
| `memmove` + `mono_copyarea` + `bit_bmove` | 8.8M | 20 % | 8384 `memmove` calls for 8 scrolls: fbcon's `SCROLL_MOVE` is `fbcon_redraw_blit()`, which compares the 1920 cells of the screen with the row below and hands the driver one `bmove` per run of *equal* cells, one text row (16 scan lines) high and under 80 bytes wide; the driver's copyarea then moves 16 strips of up to 80 bytes, one `memmove` each. The driver's whole-screen one-`memmove` path (30 KB, ~150k cycles) is never reached, because this fbcon never issues a full-height move in `SCROLL_MOVE` (only `WRAP_MOVE` / `PAN_MOVE` do, and those need a virtual screen larger than the 32 KB). |
| `fbcon_redraw_blit` + `bit_putcs` + `mono_imageblit` + `fb_pad_aligned_buffer` + part of `memcpy` | 4M | 9 % | the cell compare (280k cycles per scroll by itself) and the redraw of changed cells |
| user space (hush, uClibc) | 6.7M | 15 % | parsing and running eight `echo` builtins: 0.8M cycles, 50 ms, per line, see `thoughts/20261203_exec_and_shell_command_cost.md` |
| `do_con_write` + `n_tty_write` + `notify_write` + notifier chains + `con_is_visible` | 2.3M | 5 % | about 2000 cycles per character through the tty layer and the VT |
| the tick (`__timekeeping_advance`, `decay_load`, `update_load_avg*`, `mul_u32_u32`, `__muldi3`, `__mulsi3`, `sched_tick`...) | ~11M | 25 % | 137 ticks in 2.74 s at 70-100k cycles each, `thoughts/20261203_tick_and_wakeup_cost.md` |
| cursor (`bit_cursor`, `soft_cursor`), `memset`, `console_flush_all`, `_prb_read_valid`, the rest | ~11M | 26 % | spread over 500 functions |

Levers, in the order to try, each measured with the same bracket (`sync; echo ... x8; cd /`
under `tools/shell-drive.py`, the profile scripts are in the BusyBox item's `build/shell-test/xip/prof/`):

1. **Drop `FBINFO_READS_FAST` and `FBINFO_HWACCEL_COPYAREA`** so fbcon picks `SCROLL_REDRAW`:
   the compare stays, the equal runs are left alone instead of being bmoved strip by strip, the
   changed cells are blitted (16 byte stores a glyph). Expected to remove most of the 8.8M; costs
   a redraw of every changed cell, which for a scrolling log is most of a row per line anyway.
2. **A copyarea that moves a strip as one block**: when `sx == dx` and the width is the whole
   line the driver already does one `memmove`; a strip of 16 lines x N bytes could be moved with
   a `movem`-based inner loop instead of 16 `memmove` calls with their setup. Smaller gain.
3. **Teach fbcon (a patch in `kernel/patches/`) to move the whole region in one bmove when the
   driver says reads are fast and the move is full width**, which is what the pre-5.17
   `SCROLL_MOVE` did: one 30 KB `memmove`, 150k cycles, 10 ms at 16 MHz. The biggest gain, a
   kernel patch to maintain.
4. The tty layer's 2000 cycles per character (`do_con_write` per character with `notify_write`
   and `con_is_visible` per call) is the VT's design; `CONFIG_VT_CONSOLE` tuning will not
   change it. Measure before touching.

Not here: the tick (own thought), the exec cost (own thought), scrolling by moving the Shifter
base (the console item ruled it out: `yres_virtual` cannot exceed the 32 KB).

## 2026-12-27: Lever 3 done, with a movem copy

The maintainer reported it from use: output fast, scrolling very slow. Patch 0015 makes
`SCROLL_MOVE` one full-width bmove when the driver sets `FBINFO_READS_FAST` (lever 3); patch 0016
does that copy with `movem` (the idea in lever 2). Lever 1 was not tried.

Seconds to `cat` a 40-line file from the shell, the time of an empty file (1.2 s at 16 MHz, 2.4 to
2.6 s at 8 MHz) subtracted, XIP root in Hatari:

| Text, machine | Before | 0015 | 0015 + 0016 |
| --- | --- | --- | --- |
| `dmesg`, Mega STE 16 MHz | 14.1 | 6.8 | 5.1 |
| `dmesg`, ST 8 MHz | 36.1 | 15.6 | 11.1 |
| `ls -l /bin`, Mega STE 16 MHz | 6.8 | 4.9 | 3.9 |
| `ls -l /bin`, ST 8 MHz | 17.4 | 11.3 | 8.5 |

Correction to the seed section: `fbcon_redraw_blit()` hands the driver one bmove per run of
*changed* cells and skips equal ones. That is why `dmesg` was slower than `ls -l`, whose columns
line up, and why a benchmark of near-identical lines hides the cost.

Checked: `fbcon-test.sh`, `shell-test.sh` (xip and ext2), and scrolling up, down and inside a scroll
region against the old kernel's screen (same text, cursor blink aside). Not run on the Mega STE;
the remaining time is not profiled.

## 2026-12-27: fbcon replaced by a text console driver

After 0015 and 0016 the maintainer still found it much slower than TOS's VT52 and asked whether a
framebuffer is needed at all. A profile of `cat` of 40 `dmesg` lines at 16 MHz (92.6M cycles, the
program start included): the scroll copy 18 %, fbcon and the driver 10 %, `memcpy` / `memmove` /
`memset` 15 %, timekeeping, scheduler and interrupts 27 %, VT and tty 9 %, printk 5 %.

Patch 0017, `drivers/video/console/atarist_con.c`, is a `struct consw` as `vgacon` is: glyphs go
straight into the screen, and a scroll moves the Shifter's base by one text row (1280 bytes, 5 x 256,
so the ST's base register can do it too) in a 64 KB block of 51 rows, with a copy only when the
window reaches the end. The VT's character cells scroll the same way. This reverses the seed's "not
here: scrolling by moving the Shifter base", which assumed TOS's 32 KB. fbdev, fbcon and
`atarist_fb` are no longer built; TOS's screen is freed.

Seconds as in the section above:

| Text, machine | 0015 + 0016 | 0017 |
| --- | --- | --- |
| `dmesg`, Mega STE 16 MHz | 5.1 | 1.8 |
| `dmesg`, ST 8 MHz | 11.1 | 4.2 |
| `ls -l /bin`, Mega STE 16 MHz | 3.9 | 1.5 |
| `ls -l /bin`, ST 8 MHz | 8.5 | 3.8 |

The estimate from the profile was 1.5 times faster; it was 2.9. `MemAvailable` is 4 KB lower. The
cursor no longer blinks. Not measured: TOS's VT52. Not run on the Mega STE.

Checked in Hatari: `fbcon-test.sh`, `shell-test.sh` (xip and ext2), 130 lines up and 70 down across
the ends of the block, scroll regions, line insert and delete, against the original kernel's
screen; a colour monitor boots with no console on the screen, as before.

## References

- `completed/20261204_busybox_userland.md` ("Results": the brackets, the profile, the per-function table).
- `completed/20261203_fbcon_st_console.md` ("Decisions": `SCROLL_MOVE` chosen for the one-`memmove`
  scroll that this profile shows is not what fbcon does; "Results": the +0.88 s that measured a
  replay, not drawing).
- Kernel: `drivers/video/fbdev/core/fbcon.c` (`fbcon_scroll`, `fbcon_redraw_blit`,
  `updatescrollmode_accel`), `drivers/video/fbdev/core/bitblit.c` (`bit_bmove`, `bit_putcs`),
  `drivers/video/fbdev/atarist_fb.c` (`mono_copyarea`), `drivers/tty/vt/vt.c` (`do_con_write`).
- `project/lessons.md` § "Hatari's control socket" (the profiler from breakpoint scripts).
