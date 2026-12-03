---
type: code
priority: Must Have
band: mvp
depends_on: [first_boot_hatari_natfeats, ttp_kernel_loader]
---

# ACSI host driver on the ST DMA chip

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |
| Backlog | 2026-12-03 |
| Active  | 2026-12-03 |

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

## 2026-12-03: Criteria revision

The item was written before the dev-server constraint was recorded: there is no path from the
development machine to the maintainer's Mega STE, so the real-hardware criterion could never be
verified by the session that closes the item. The maintainer decided at activation that it
leaves this item and joins the initiative's real-hardware acceptance run, where the Mega STE
cache / DMA snooping question already waits for the same session on the machine.

**Criterion 4 removed:** "On the real Mega STE with an ACSI2STM or UltraSatan the same partition
mounts as root." Now recorded in `backlog/20261203_atari_st_nommu_linux.md` under "Open questions
(dated)" as part of the Mega STE acceptance run. The out-of-scope list names the exclusion.

**`depends_on` extended** with `ttp_kernel_loader`: a boot with a `root=` line goes through
`LINUX.TTP`, and the two-partition image this item builds carries the loader on its FAT partition.
Both dependencies are completed.

## 2026-12-03: Promoted to active

Acceptance criteria reaffirmed with the revision above (criterion 4 to the initiative, dependency
on the loader recorded); out-of-scope list reaffirmed with the real-hardware exclusion added.

Starting point: the first-boot kernel (`completed/20261203_first_boot_hatari_natfeats.md`, 956 KB,
2764 KB free after init, `atarist_defconfig` without `CONFIG_BLOCK`, SCSI, partition parsers,
ext2, FAT, VT or SYSFS) booted through `LINUX.TTP` (`completed/20261203_ttp_kernel_loader.md`,
`docs/boot-handoff.md`). `tools/hatari-ttp-boot.sh -A` already boots from an ACSI image's FAT
partition, with EmuTOS reading the disk; this item makes the kernel read it. The MFP side exists
(`IRQ_ATARIST_FDC`, GPIP5, in `asm/atarist.h`); the DMA chip registers ($FFFF8604 data / sector
count, $FFFF8606 mode / status, $FFFF8609 / $FFFF860B / $FFFF860D address) do not.

Plan, in order: (1) decide and record SCSI host versus plain block driver (least code on a
no-MMU kernel wins, both configurations measured if in doubt) and ext2 versus FAT for the root;
(2) the driver, polled, Hatari `--acsi` image detected, Atari partition table parsed and the
partitions in the log; (3) a two-partition image (FAT boot partition with `LINUX.TTP` and
`VMLINUX.BIN`, Linux root partition with an `/init`) built by a script in `tools/`
(`atari-hd-image` makes one DOS partition only, so the root sector is written by hand), booted
through `tools/hatari-ttp-boot.sh` with `root=` on the loader's command line; (4) the
write-then-reboot check (two Hatari runs against one image) and the 1 MB sequential read with its
throughput; (5) footprint numbers into this file and the initiative's open question, the way the
first boot reported them; (6) the boot script fails when root does not mount. Kernel patches
exported with each kernel change.

## Acceptance criteria

- In headless Hatari with `--acsi 0=disk.img`, the kernel detects the device, parses the Atari
  partition table and lists the partitions in its log.
- `mount` of the Linux partition as root succeeds and `/init` on it runs; a file written there is
  present after a reboot of the emulator.
- A sequential read of 1 MB from the partition completes without error; throughput is recorded
  in the item (no target, just the number).
- The ext2-vs-FAT decision and its reason are written in this file.

## Out of scope

- Floppy. SCSI on TT / Falcon. IDE. Write caching or any performance work beyond "it works".
- Real-hardware verification: the Mega STE run with an ACSI2STM or UltraSatan belongs to the
  initiative's acceptance run (`backlog/20261203_atari_st_nommu_linux.md`, open questions).
