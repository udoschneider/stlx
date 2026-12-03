---
type: code
priority: Must Have
band: mvp
depends_on: [first_boot_hatari_natfeats]
---

# ACSI host driver on the ST DMA chip

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |
| Backlog | 2026-12-03 |

## 2026-12-03: Split out of the initiative

Decision 3 of `backlog/20261203_atari_st_nommu_linux.md` was taken on a false premise: mainline
has **no** ACSI driver. `atari_scsi.c` is the NCR5380 driver for the TT / Falcon SCSI bus. The
ACSI block driver `drivers/block/acsi.c` was removed by Jens Axboe on 2007-07-10 ("hasn't even
been compiling for 5 years"); `acsi_slm.c`, `atari_bionet.c` and `atari_pamsnet.c` went with it.
On the Mega STE the internal hard disk is ACSI as well. This item writes the driver.

Design notes:

- The ST DMA chip ($FFFF8604 / $FFFF8606) and the MFP GPIP5 interrupt are shared between ACSI and
  the floppy controller; mainline arbitrates with `arch/m68k/atari/stdma.c`. Polled transfers
  first, `stdma` sharing once the floppy driver exists (it may never).
- Present it as a SCSI host (ACSI is a 6-byte-command SCSI subset) so the generic `sd` driver
  and the Atari partition parser do the rest, or as a plain block driver if that is less code on
  a no-MMU kernel. Decide and record.
- References: EmuTOS `bios/acsi.c` (GPLv2, same licence as the kernel, may be adapted), the
  2.6.21 `drivers/block/acsi.c` (protocol, timing, quirks of real devices), ACSI2STM and
  UltraSatan documentation (what modern devices accept), and MagiC's DMA lock and floppy handling
  (GPLv3: read for protocol and timing only, do not copy).
- Hatari: `--acsi 0=image.img`; `atari-hd-image` (shipped) creates an Atari-partitioned image.
- Root filesystem type (ext2 or FAT) is decided here: whichever mounts first with least code.

## Acceptance criteria

- In headless Hatari with `--acsi 0=disk.img`, the kernel detects the device, parses the Atari
  partition table and lists the partitions in its log.
- `mount` of the Linux partition as root succeeds and `/init` on it runs; a file written there is
  present after a reboot of the emulator.
- A sequential read of 1 MB from the partition completes without error; throughput is recorded
  in the item (no target, just the number).
- On the real Mega STE with an ACSI2STM or UltraSatan the same partition mounts as root.
- The ext2-vs-FAT decision and its reason are written in this file.

## Out of scope

- Floppy. SCSI on TT / Falcon. IDE. Write caching or any performance work beyond "it works".
