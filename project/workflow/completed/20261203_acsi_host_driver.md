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
| Completed | 2026-12-03 |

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

## 2026-12-03: Decisions: bio-based block driver, ext2 root

Measured before writing a line of driver code, by building `atarist_defconfig` plus the options
in question (43 s a build; baseline `vmlinux.bin` 976,676 bytes):

| Configuration | `vmlinux.bin` | Delta |
| --- | --- | --- |
| block layer + Atari partition parser + ext2 | 1,143,780 | +167 KB over the baseline |
| the same with MS-DOS FAT + NLS cp437 + iso8859-1 instead of ext2 | 1,160,340 | +16 KB over the row above |
| block layer + Atari partitions + ext2 + SCSI core + `sd` (no host driver yet) | 1,258,924 | +112 KB over the first row |

**Plain block driver, bio-based** (`drivers/block/atari_acsi.c`, 2,829 bytes of text): the SCSI
core plus `sd` cost 112 KB before a host driver exists, for a bus that only ever carries disks,
and a bio-based driver needs no request queue at all: `submit_bio` walks the bio's segments and
runs each as one polled READ(6)/WRITE(6) of up to 255 sectors. **ext2 for the root**: 16 KB
smaller than FAT, which also drags in NLS and a codepage decision, and ext2 gives permissions,
device nodes and an unattended `mke2fs -d` population of the image from a directory, without root
privileges on the host. Both choices are the "least code that mounts first" rule the initiative
set; the table is the reason in numbers.

**Polled, and why the lock is one mutex.** The interrupt line (MFP GPIP 5) is the byte handshake
of the command phase and the completion signal of the data phase, so an interrupt handler would
be switched on and off around every byte. MagiC's `wait_ACSI` (`kernel/bios/atari/modules/fdc.s`
in the GPLv3 sources, read for the design, nothing copied) does exactly the driver's busy wait on
GPIP bit 5 against the 200 Hz tick whenever it cannot sleep, and in preemptive mode checks GPIP
first, arms MFP channel 7 and sleeps on it; one `dma_sem` plus `flock` covers FDC and ACSI
together, as `stdma.c` does on the MMU Ataris. The driver's single `acsi_lock` is that lock; the
interrupt-driven data phase is `thoughts/20261203_acsi_interrupt_wait.md`.

**Command sequence** from EmuTOS `bios/acsi.c` (GPLv2): DMA address and sector count first, FIFO
cleared by toggling the direction bit with the sector count register selected, A1 low on the
first command byte (target in its top three bits), 0x1f marker for opcodes above 0x1e (READ
CAPACITY), the last byte written with DMA enabled, status from the data register. EmuTOS's STE /
Mega STE workaround (two word writes instead of one long write of data and mode, C025913-38 DMA
chip corruption) is in, selected by the `_MCH` cookie the loader hands over, which `config.c` now
keeps in `atarist_machine`. Hatari's `hdc.c` was read to confirm what the emulator expects: it
starts a new command when A1 is low, raises the interrupt after every accepted byte and 1000
cycles after a transfer, and transfers when the mode write enables DMA.

**Device naming**: `/dev/acsi<target>` and `/dev/acsi<t>p<n>` on major 28 (the old ACSI major),
so the kernel's `root=` name lookup and a `mknod` from user space agree without devtmpfs.

## 2026-12-03: Results

Verified with `tools/acsi-root-test.sh` on the kernel of patch 0005 (`build/linux` commit
`111d5b7`) and repo commit `d7489b9`:

| Run | Result |
| --- | --- |
| Mega STE 16 MHz, cache on (`-o "cpu=16 cache=on"`), boot 1 | `acsi0: target 0, Hatari EmulatedHarddisk, 16384 KB`, ` acsi0: AHDI p1 p2`, `VFS: Mounted root (ext2 filesystem) on device 28:2`, `marker written`, 1 MB read in 2581 ms: **396 KB/s** |
| same image, boot 2 | `marker found: written by stlx rootinit on the first boot`, 1 MB in 2604 ms: 393 KB/s; no "unchecked fs" warning because rootinit remounts read-only before power-off |
| Mega STE as EmuTOS leaves it (8 MHz, no cache), two boots | marker written then found; 4515 / 4525 ms: 226 KB/s |
| stock ST 8 MHz (`-m st -c 8`, 32-bit register access path), two boots | marker written then found; 4532 / 4525 ms: 225 KB/s |
| failure paths | missing `/root` in the initramfs: exit 3 (panic); `-R` without a root line: exit 6; `-e` text absent: exit 7 |

**Where the time goes.** Hatari's `--trace scsi_cmd` shows 16 commands for the 1 MB (255 + 1
sectors per 128 KB readahead window), a timed build put each at about 0.9 ms, so the driver is
16 ms of it; `/proc/stat` around the read shows the rest as system time, none idle: the page
cache, bio and copy path costs about 34 CPU cycles per byte on this kernel.
`thoughts/20261203_block_read_path_cpu_cost.md` has the profile to run. The first-boot item's
"4-7 s of emulated 16 MHz time" was most likely measured at 8 MHz too: EmuTOS leaves the Mega STE
at 8 MHz, and only the loader's `cpu=16 cache=on` switches it.

**Footprint on the Mega STE 4 MB configuration** (`atarist_defconfig` with block layer, Atari
partitions, ACSI driver, ext2; first-boot numbers in brackets, from `completed/20261203_first_boot_hatari_natfeats.md`):

| Measure | Value |
| --- | --- |
| `vmlinux.bin` (text + data) | 1,169,796 bytes, 1143 KB (976,676, 954 KB): **+189 KB** |
| `size vmlinux` | text 974,922, data 187,950, bss 30,253 (804,524 / 168,096 / 27,469) |
| of which the driver (`atari_acsi.o`) | text 2,829, bss 1,033 |
| block layer / partition parsers / ext2 objects | text 127,467 / 5,559 / 36,864 |
| resident after load, with bss | 1173 KB (982 KB); init sections 68 KB (64 KB) |
| RAM seen by the kernel (`MemTotal`) | 2876 KB (3064 KB) |
| free before `/init` (`late_initcall_sync`) | 2204 KB (2740 KB) |
| `Slab` | 576 KB (220 KB): **+356 KB**, see `thoughts/20261203_block_layer_slab_footprint.md` |
| page cache after mounting the root (`Cached` + `Buffers`) | 108 KB |
| `MemFree` in rootinit (78 KB program plus its 64 KB buffer) | 1952 KB; `MemAvailable` 1640 KB |

So the disk costs about 190 KB of image and about 360 KB of boot-time slab; 2.2 MB stay free
before init, 1.6 MB available with the root mounted and a libc program running. Written into
the initiative's open question.

**Found on the way, now recorded:**

1. *`root=` needs `/root` in the initramfs.* The kernel mounts the root device on `/root` and
   pivots; the hand-written `initramfs.list.in` had no such directory and the mount failed with
   `error -2` while the device and partitions were all listed. Lesson: `project/lessons.md`
   § "A custom initramfs list needs /root".
2. *`udelay(20)` is six loop iterations here.* The 68000 `__const_udelay` shifts
   `loops_per_jiffy` (6304 at HZ=50) right by 11; the driver counts register reads instead.
   Lesson: `project/lessons.md` § "Do not time hardware with udelay()".
3. *libgcc's division helpers must be linked in together.* `relocation truncated to fit:
   R_68K_PC16` out of `lb1sf68.S` when uClibc pulls them from the archive one by one;
   nugget-linux's `-Wl,-u,...` list in `tools/userbuild.sh` fixes it. Lesson: `project/lessons.md`
   § "Link 68000 user programs with libgcc's division helpers pulled in together".
4. *`atari-hd-image` writes a DOS MBR*, which TOS reads but the kernel's Atari parser does not;
   `tools/mkacsi-image.sh` writes the AHDI root sector itself and keeps the FAT16 recipe.
5. *A present initramfs `/init` wins over `root=`*, so the root boot passes `rdinit=/none`; the
   kernel logs that it ignored it and mounts the partition. Documented in the boot script and README.
6. Hatari flushes the Mega STE's external cache on every ACSI DMA transfer (`hdc.c`,
   `MegaSTE_Cache_Flush`), which suggests the hardware does; the real-machine question in the
   initiative stays open, with this as a data point.

**Spawn-outs:**

- `project/lessons.md` § "Link 68000 user programs with libgcc's division helpers",
  `project/lessons.md` § "A custom initramfs list needs /root" and
  `project/lessons.md` § "Do not time hardware with udelay()".
- `thoughts/20261203_acsi_interrupt_wait.md` (MagiC's sleep-on-GPIP5 pattern and the shared DMA
  lock for a floppy driver), `thoughts/20261203_block_read_path_cpu_cost.md` (34 cycles per
  byte), `thoughts/20261203_block_layer_slab_footprint.md` (356 KB of slab).
- The initiative (`backlog/20261203_atari_st_nommu_linux.md`): footprint numbers and the ext2
  decision into its open questions. Operational knowledge is in `README.md` ("Root on an ACSI
  disk"), `docker/README.md` and the script headers; no `project/reference/` doc.

Commits: `32cc747` kernel (patch 0005, initramfs `/root`), `81e6ede` rootinit and
`tools/userbuild.sh`, `d7489b9` image tool, boot checks, test harness, READMEs.

## 2026-12-03: Close-out

Acceptance criteria walked with fresh runs of `tools/acsi-root-test.sh` (Mega STE with
`-o "cpu=16 cache=on"`, logs `build/acsi-test-16/run1.log` and `run2.log`) on repo commit
`d7489b9` with kernel patch 0005:

1. Device detected, Atari partition table parsed, partitions in the log: **verified**,
   `acsi0: target 0, Hatari EmulatedHarddisk, 16384 KB` and ` acsi0: AHDI p1 p2`.
2. Root mounts from the Linux partition, `/init` on it runs, a written file is present after a
   reboot: **verified**, `VFS: Mounted root (ext2 filesystem) on device 28:2`, boot 1 `marker
   written`, boot 2 on the same image `marker found`; the same on the 8 MHz ST configuration.
3. 1 MB sequential read without error, throughput recorded: **verified**, 2581 ms, 396 KB/s at
   16 MHz with cache (226 KB/s at 8 MHz), in the "Results" section.
4. ext2-vs-FAT decision and reason in this file: **verified**, "Decisions" section.

Out of scope, confirmed not drifted into: no floppy, no TT / Falcon SCSI, no IDE, no write caching
or other performance work (the throughput was measured and explained, not improved), and the real
Mega STE run is the initiative's. The pre-existing checks (`tools/hatari-ttp-boot.sh` from the
GEMDOS drive and with `-A`, `tools/hatari-boot.sh`) still exit 0; `-R` without a root line exits
6 and `-e` with an absent text exits 7.

**Intervention level: minor.** The maintainer answered the three activation questions and
pointed at the MagiC sources and the vault page for the DMA wait and interlock design, which
confirmed the polled approach and became the interrupt-wait thought; the detours (missing `/root`
in the initramfs, libgcc's PC16 relocations, `udelay` precision, the 8 MHz EmuTOS default behind
the "identical at 8 and 16 MHz" timing) were found and fixed from the logs, Hatari's command trace
and `/proc/stat`. Recorded in `project/instrumentation/closeouts.csv`.

Spawn-outs are listed in the "Results" section above and were written with it.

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
