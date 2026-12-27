---
type: code
priority: Should Have
depends_on: [busybox_userland, loader_cmdline_beyond_basepage]
---

# Shell usability: the notes from the first Mega STE session

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-27 |
| Backlog | 2026-12-27 |
| Active  | 2026-12-27 |
| Completed | 2026-12-27 |

## 2026-12-27: The notes, and the sparring

The maintainer's notes from the first hour at the installed shell on the Mega STE, verbatim:
"mkdir - command not found"; "do we have top as well? What about virtual terminals?"; "do it.
Also w/mem also missing. Also uname just prints 'uClinux' ... no arch"; "shutdown also missing";
"btw ... `reboot` gives a kernel panic". The last one is its own thought
(`thoughts/20261227_reboot_panic_mega_ste.md`): it needs the panic text, and Hatari reboots
cleanly. The rest is this item.

Sparring, compressed (the maintainer decided with "do it" after the costs were laid out):

- *The applet set was deliberate.* `completed/20261204_busybox_userland.md` chose a "look
  around" set because every byte of BusyBox's text is copied per process on the ext2 root.
  Counter: a shell one cannot make a directory in is not a shell to use; BusyBox marks mkdir,
  rmdir and touch NOFORK (they run inside hush) and rm, cp, mv, ln, chmod NOEXEC (a vfork, no
  exec), so the per-process copy does not grow by a process, only the text by some 10-15 KB.
  Added. `w` was not: it needs utmp, which nothing here writes, so it would print nothing.
  "w/mem" is read as top's memory view (`top -m`, FEATURE_TOPMEM); if it meant something else
  the maintainer will say.
- *top repaints the screen, the slow path.* About a third of a second per scrolled line at
  16 MHz; a repaint in place is cheaper but a 5-second interval would still spend a visible
  share of the CPU on itself. Added anyway, with the note to use `-d 10` or `-b -n 1`; the
  README does not advertise it.
- *shutdown.* BusyBox has no such applet; poweroff, reboot and halt signal init. A hush function
  in `/etc/profile` (`shutdown [-h|-r] [now]`) costs nothing and needs `HUSH_FUNCTIONS`, which the
  root's shell did not have. Added as a function, not a script: no `binfmt_script`, no exec.
- *Virtual terminals.* The kernel has them (VT with fbcon; Alt+F1..F12 switch in the default
  keymap, and the ST keyboard driver reports Alt and F1..F10). Nothing used them: one node, one
  shell. The cost is not the VT (a 4 KB screen buffer) but the shell on it, about 300 KB of
  BusyBox text and data per terminal, against 1.4 MB free; two idle shells plus a three-stage
  pipeline on the first terminal would not fit. Decision: tty2 and tty3 exist, and each gets its
  shell the first time the console is switched to it. `stlxinit` runs a copy of itself per
  terminal (`stlxinit -w N`, 58 KB) that sleeps in `VT_WAITACTIVE` and exits when the terminal
  is shown; then the shell starts there, and a waiter again when it exits. Three terminals, not
  more: the third is for a stuck second; a fourth buys nothing on 4 MB.
- *tty0 is the wrong device for the first shell.* `/dev/tty0` is whichever console is shown, so a
  shell on it would write onto the second terminal's screen once that is active. The first shell
  moves to `/dev/tty1`; the log line the tests wait for changes with it.
- *uname.* `uname` alone prints the system name, which is "uClinux" on every no-MMU m68k kernel
  (`arch/m68k/Makefile` defines `UTS_SYSNAME` so); `uname -a` has the machine and the kernel's
  default hostname, `atarist`. A kernel patch renaming the system to "Linux" and a
  `sethostname("stlx")` in init were made and dropped the same hour: the maintainer, after
  `uname -a`, "so uname might be alright", and one deviation from upstream less is worth more
  than the word. `uname -a` reads "uClinux atarist 7.3.5-... m68k GNU/Linux".
- *xip variant.* Its inittab gets tty2 and tty3 respawn lines too, so the shell test's VT steps
  hold for both variants; there the text is shared and the extra shells cost their data only.
  Its free-memory numbers in `results.txt` move by that; it is the measured alternative, not the
  installed root.

## Acceptance criteria

- mkdir, rmdir, touch, rm, cp, mv, ln, chmod and top are in the root's BusyBox: the shell test's
  run A makes a directory and a file and lists them, and shows one shot of `top -b -n 1` with its
  `Mem:` line.
- `shutdown` is a shell function (`type shutdown` says so) taking `-h` and `-r`.
- Before any switch one shell runs, plus one waiter per further terminal (`ps` in run A).
- Alt+F2 shows a second terminal whose shell starts then; `tty` there prints `/dev/tty2`; Alt+F1
  returns to the first terminal with its screen as it was (run A's a21 and a22 screenshots).
- `uname -a` reads "uClinux atarist ..." on both root variants (run A).
- The install test still passes (the tty1 log line, the installed root's boot).
- README section C names shutdown and the two further terminals.

## Out of scope

- The reboot panic on the Mega STE: `thoughts/20261227_reboot_panic_mega_ste.md`.
- `w` (no utmp), `who`, `watch`; line editing or history in hush (the BusyBox item's decision).
- A keymap other than US: `thoughts/20261203_german_keymap.md`.

## 2026-12-27: Close-out

Shipped in commit `07835f0`. Verification: `tools/build-all.sh` green; `tools/shell-test.sh`
both variants, all runs (A, B, C) passed; `tools/install-test.sh -r "install boot2 folder"`
passed (the tty1 log line, the installed root's boot, the LINUX.CFG run); `tools/floppy-test.sh`
passed on the fresh dist. Two false starts on the way, both the test's: `head -3` is not an
option of this BusyBox head (`-n 3`), and `tty` is not an applet (`ls -l /proc/$$/fd/0`
instead); and `/dev/tty2` wrapped across two screen lines, so the check greps `tty[0-9]` out.

Acceptance criteria:

- mkdir, rmdir, touch, rm, cp, mv, ln, chmod and top in the root's BusyBox: **verified**, run A's
  a19 (directory and file made and listed) and a20 (`top -b -n 1`'s `Mem:` line).
- `shutdown` a function with `-h` and `-r`: **verified**, a19 shows "shutdown is a function"; the
  branches are the one-line case in `tools/mkroot.sh`'s profile.
- One shell and one waiter per further terminal before any switch: **verified**, a19's `ps` on
  the ext2 root shows `-sh`, `stlxinit -w 2`, `stlxinit -w 3` (84 KB each as the kernel counts
  them); on the xip root three shells, by design.
- Alt+F2 brings up the second terminal with its shell, `/dev/tty2` as its fd 0; Alt+F1 returns
  to the first with its screen intact: **verified**, a21 and a22 on both variants; the log shows
  "shell on /dev/tty2" only after the switch on the ext2 root.
- `uname -a` reads "uClinux atarist ..." on both variants: **verified**, a20.
- The install test still passes: **verified**, the subset above.
- README section C names shutdown and the terminals: **verified**, the rewritten step 7.

Out of scope: the reboot panic (left to its thought), `w`/`who`/`watch` and line editing (not
added), the keymap (not touched). **Confirmed not drifted into.**

Intervention level: **light**: the maintainer withdrew the uname point ("so uname might be
alright") after a kernel patch had been made for it; the patch was dropped. Everything else was
the maintainer's notes implemented as asked.

Spawn-outs: `thoughts/20261227_reboot_panic_mega_ste.md`,
`thoughts/20261227_hd_unbootable_after_linux.md` (both from the same session's notes). The ext2
root's free memory after the command sequence is in `build/shell-test/ext2/results.txt` for the
record; the BusyBox grew by the applets, the shell by the function.
