---
type: code
band: mvp
depends_on: [atari_st_nommu_linux]
summary: |
  `reboot` at the installed shell panics the kernel on the Mega STE, while in Hatari the same
  image restarts cleanly into TOS and LINUX.TTP. Needs the panic's first lines from the machine;
  suspects are the reset path (TOS's reset vector through _sysbase, the 16 MHz cache state) and
  the ACSI sync before it.
---

# `reboot` panics on the Mega STE

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-27 |

## 2026-12-27: Reported from the first Mega STE session

The maintainer: "btw ... `reboot` gives a kernel panic". `poweroff` was not mentioned as failing.

What the path is: BusyBox's `reboot` sends SIGTERM to PID 1; `stlxinit`'s handler says
"rebooting", SIGTERMs everything, syncs, remounts the root read-only and calls `reboot(2)` with
`RB_AUTOBOOT`; the kernel's `machine_restart` runs `atarist_reset()` (patch 0001): interrupts
off, the `reset` instruction, then a jump to TOS's reset handler at `_sysbase + 4` when
`_sysbase` (0x4f2) looks like a ROM address, else to 0xe00000.

What Hatari does with the release image and the same command, typed through the control socket:
"stlx init: rebooting", "reboot: Restarting system", then EmuTOS comes up and the autostart runs
LINUX.TTP again through LINUX.CFG. No panic, so the difference is the machine or its TOS.

Suspects, to be sorted by the panic text (the first lines, or a photo of the screen):

1. The panic comes *before* the reset: the sync or the remount hits the ACSI device while the
   shell's SIGTERM is being handled, or an ext2 error on the real card; the text would name a
   filesystem or the driver.
2. `_sysbase` is not what the loader left: the kernel's low memory use, or TOS 2.06 keeping it
   elsewhere than EmuTOS; then the jump goes to 0xe00000, the ROM's first word, which on TOS 2.06
   is a `bra` to the reset code and should work, but "hope" is in the comment for a reason.
3. The Mega STE's cache: `cpu=16 cache=on` leaves the CPU control register ($ffff8e21) set
   through the `reset` instruction, which resets peripherals, not the CPU; TOS's reset code may
   not expect the cache on while it tests memory.
4. A panic that is really the *next* boot's: TOS restarts, LINUX.TTP autostarts (if the maintainer
   set that up) and that boot fails, which would look like a panic right after `reboot`.

Ask for the text, then reproduce the candidate in Hatari (a `--machine megaste` run with TOS 2.06
instead of EmuTOS would cover 2 and 3). Until then the way back to TOS is `poweroff` and the
power switch, or `shutdown -h`.
