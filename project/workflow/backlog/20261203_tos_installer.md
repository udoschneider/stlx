---
type: code
priority: Must Have
band: mvp
depends_on: [ttp_kernel_loader, acsi_host_driver, busybox_userland]
---

# TOS-side installer: partition an ACSI device and deploy the system

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |
| Backlog | 2026-12-03 |

## 2026-12-03: Split out of the initiative

The last piece of `backlog/20261203_atari_st_nommu_linux.md`'s third criterion: a program run
from TOS that prepares an ACSI device and copies the system onto it, so a user with a stock ST, an
ACSI2STM and a floppy or SD card can get to the Linux shell without a Linux machine in the loop.

Design notes:

- Writes an Atari partition table with a FAT boot partition (TOS-readable: kernel, `LINUX.TTP`,
  optional initramfs) and a Linux root partition (type per the ACSI driver item).
- Writes the root filesystem image produced by the build onto the root partition. The image is
  built on the host; the installer only copies sectors.
- Reference for partitioning on the ST side: CHZPart (`<vault_root>/wiki/CHZPart.md`), EmuTOS's
  partition code, the Atari AHDI partition layout documentation.
- A Linux-based install disk is the alternative once Linux itself is reliable; not this item.

## 2026-12-04: The root shape is decided here

`completed/20261204_busybox_userland.md` built the shell's root in two shapes and left the choice
to this item: BusyBox in an `INITRD.CPI` on the FAT partition (text mapped in place and shared,
BusyBox init with an inittab, the ACSI partition mounted on `/root`; `MemAvailable` 1140 KB,
boot to init 13.2 s at 16 MHz) or BusyBox on the ext2 partition (text copied per process,
`userland/stlxinit.c` as init; 1096 KB, 8.1 s). `tools/mkroot.sh -x` / `-e` stage them,
`tools/shell-test.sh` tests both. Whichever this item writes to the disk becomes the design; the
second criterion below and the initiative's third ("the root filesystem is a partition on an
ACSI device") are reworded here if the initramfs shape is chosen (the partition then holds what
persists, mounted on `/root`). Dependency on the BusyBox item added for this.

## Acceptance criteria

- Run from EmuTOS on a blank Hatari ACSI image, the installer creates the two partitions, copies
  kernel, loader and root image, and prints a summary; it refuses a non-blank device unless
  told otherwise.
- After the installer finishes, starting `LINUX.TTP` from the FAT partition boots to the BusyBox
  shell on the root partition, in Hatari and on the Mega STE.
- The build produces the installer and all files it needs in one output directory copyable to a
  floppy image or SD card.

## Out of scope

- Resizing or preserving existing partitions. A Linux-side installer. Anything graphical.
