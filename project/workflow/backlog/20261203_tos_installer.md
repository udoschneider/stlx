---
type: code
priority: Must Have
band: mvp
depends_on: [ttp_kernel_loader, acsi_host_driver]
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
