---
type: code
band: v1.0
summary: |
  German keyboard layout on the ST console: a BusyBox bkeymap built on the host (loadkeys -b) and
  loaded by loadkmap, plus the umlaut question (Latin-1 keysyms against the CP437 8x16 font, no
  CONSOLE_TRANSLATIONS in the kernel). Seeded from the BusyBox item; US layout accepted until then.
---

# German keymap on the console

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Seeded at the BusyBox item's promotion

The console item (`completed/20261203_fbcon_st_console.md`) accepted the kernel's US keymap and
left the German layout to user space; the BusyBox item (`completed/20261204_busybox_userland.md`)
kept it out of its applet set. What it takes, found while sparring that item:

- IKBD scancodes are physical positions, so the keycode table in `atarist_kbd.c` is the same on a
  German keyboard; only the keysyms differ. BusyBox's `loadkmap` (a NOEXEC applet, one text copy
  per run) loads a binary keymap in its own `bkeymap` format, which `loadkeys -b` writes on the
  host (kbd 2.7.1 and `ckbcomp` are installed on the dev server, `/usr/share/keymaps` is not, so
  the keymap source comes from `ckbcomp de` or a file kept in the repo).
- The letters and punctuation work with that alone. The umlauts do not: `de-latin1` keysyms for
  ä ö ü ß are Latin-1 bytes, the kernel has no `CONSOLE_TRANSLATIONS` (the console item switched
  it off for size), and `font_8x16.c` is in CP437 order, so 0xE4 draws as Σ. Either
  `CONSOLE_TRANSLATIONS` comes back (measure its text and the consolemap data) with a Latin-1 to
  CP437 translation, or a Latin-1 ordered font replaces the CP437 one, or the umlauts are
  accepted as the wrong glyphs for a "see it boot" machine.
- No dead keys (`de-latin1-nodeadkeys`), since nothing composes.

Open: which of the three umlaut answers; whether the keymap is loaded by the inittab at boot
(one more exec per boot) or by the user.
