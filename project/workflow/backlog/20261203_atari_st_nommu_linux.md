---
type: initiative
priority: Must Have
band: mvp
---

# Linux on a no-MMU Atari ST

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |
| Backlog | 2026-12-03 |

## 2026-12-03: Initial thought

### Trigger

Hackaday (2026-06-19) reported mainline Linux v7.1-rc6 booting on a 68008 (Mackerel-08, 3.5 MB).
nugget-linux then put Linux 7.3.5 on a stock 4 MB Macintosh Plus from floppies, with BusyBox,
networking and a Nano-X desktop. Both are no-MMU 68000 builds of a current kernel. Nothing
comparable exists for the Atari ST: the only ST-specific attempt (Matthias Reis,
linux-m68k-atarinommu, August 2016, Linux 4.8-rc3) stalled after a week of commits. The
Debian/m68k work on TT, Falcon and CT60 is MMU Linux and does not transfer.

### Stated goal

**"Nothing FreeMiNT cannot do; I want to see Linux boot on an ST."** Agreed in sparring as the
project's honest scope. Anything that does not make the boot more complete or more repeatable is
out of scope. Not a daily driver, not a FreeMiNT replacement.

### Target hardware

- CPU: plain 68000, no MMU. **8 MHz must boot; 16 MHz (Mega STE) is the usability floor.**
- RAM: 4 MB ST-RAM. Smaller machines are not a target.
- Primary real machine: the maintainer's **Mega STE**. Kernel should enable the Mega STE
  16 MHz / cache control register during platform init.
- Display: **ST hi-res mono, 640x400x1** via the Shifter framebuffer. Colour modes later if ever.
- Input: IKBD keyboard via the ACIA at $FFFC00.
- Storage: **ACSI** (ACSI2STM, UltraSatan, real disk) with the **Atari partition table**.
  Mainline has both drivers; neither has been run on a no-MMU 68000.
- Network: later. EtherNEC / NetUSBee (NE2000, polled off MFP timer D) is already in mainline
  for the MMU Ataris and is the obvious path when the time comes.

### Decisions taken in sparring

1. **Build system: fork nugget-linux / mackerel-linux, not Nerves.** The ask was "never compile
   toolchains, kernel, Buildroot and BusyBox by hand"; nugget already does that (crosstool-ng
   m68k uClinux, uClibc-ng, elf2flt, BusyBox, Docker build, one script producing boot media).
   Nerves is the mental model only. Buildroot gained an m68k no-MMU patch in May 2026 (linuxmd,
   reused by the Jaguar port) if Buildroot proper is wanted later.
2. **Boot: a TOS program, as a `.TTP` so it takes a command line.** TOS sizes RAM, initialises
   hardware and reads the kernel from any medium TOS can read. The loader copies the kernel to
   its link address, passes the command line and `phystop`, disables interrupts and jumps, like
   `bootstra.tos` on the 68030 machines. Booting straight from a partition is a later idea.
3. **Root filesystem: a real partition on ACSI**, ext2 or FAT, with only a small initramfs in
   RAM. Needs a TOS-side installer that partitions, writes the Linux partition and copies kernel
   and loader onto the FAT boot partition. A Linux-based install disk is a later alternative.
4. **Console: ST hi-res framebuffer + IKBD keyboard is the first milestone's deliverable.**
   fbcon + vt + fb core + atafb + font is roughly 150–250 KB of kernel text; the Mac Plus in
   nugget proves it fits in 4 MB. Serial on the MFP stays as the debug path because every crash
   before fbcon initialises is otherwise invisible.
5. **Kernel tree: fourth-layer fork for speed.** mainline -> mackerel-linux -> nugget-linux ->
   this. Upstreaming the Atari ST as a no-MMU platform (next to ColdFire / Dragonball in Geert's
   m68k tree) is explicitly deferred "until the need arises". Cost accepted: a pinned kernel and
   inheriting the 68000 merge if Mackerel stops rebasing.
6. **Development loop: Hatari first, Mega STE as acceptance test.** Headless Hatari with the SDL
   dummy drivers, `--harddrive` to expose the build output as drive C, `--acsi` for the partition
   tests, `--auto` to start the TTP, `--conout 2` for TOS console output, **`--natfeats on` plus
   the kernel's ARAnyM NatFeats console driver (arch/m68k/emu/nfcon) for early printk to the host**,
   `--run-vbls` to terminate, `--trace` / `--parse` for the debugger, hconsole for screenshots.
   Runnable in CI under podman. Where Hatari and the real Shifter / GLUE / MFP disagree, the
   Mega STE decides.

### Open questions (carry into backlog)

- **Memory on 4 MB without an MMU.** No demand paging, flat binaries copied whole, no
  copy-on-write fork (vfork only), free memory fragments and cannot be compacted. ACSI + ext2 +
  page cache + fbcon + MFP resident at once has no precedent at 4 MB (nugget has no block device).
  *Decision deferred until measured:* first Hatari boot must report kernel footprint and free
  memory after init. Only then decide whether the 8 MHz / 4 MB STFM is a full target or a
  "boots a shell" target, and what gets dropped if it does not fit.
- Does Hatari's TOS image situation (Debian package, EmuTOS) work headless out of the box?
- How much of atafb / atakeyb / atari_scsi survives the move to CONFIG_MMU=n unchanged, versus
  the Mackerel-style rewrite of the platform entry, interrupt and memory setup code?
- Loader details: supervisor mode, where TOS keeps its own data in low RAM, cache flush on the
  Mega STE, passing `phystop` and the command line in a form the kernel's Atari boot-info code
  (or a new no-MMU variant of it) understands.

### Rejected in sparring

- Floppy boot sector (nugget's route): limited to 720 KB, reimplements what TOS already does.
- Cartridge ROM execute-in-place (Jaguar route): the ST cartridge port is 128 KB.
- ROM replacement at $E00000 (Reis 2016): needs hardware changes to every machine.
- Serial console as the first milestone: maintainer wants output on the machine itself.

## References

- Hackaday, "Running Modern Linux On A 68008" (2026-06-19):
  https://hackaday.com/2026/06/19/running-modern-linux-on-a-68008/
- Mackerel project log, mainline v7.1 on a 68008:
  https://hackaday.io/project/183861-mackerel-68k-linux-sbcs/log/248289-mainline-linux-71-on-a-motorola-68008-the-slowest-still-supported-cpu
- crmaykish/mackerel-linux (68000 / no-MMU platform merge): https://github.com/crmaykish/mackerel-linux
- ActionRetro/nugget-linux (Mac Plus, Linux 7.3.5, floppy boot, 4 MB): https://github.com/ActionRetro/nugget-linux
- cakehonolulu, Linux on the Atari Jaguar (7.2-rc1, XIP from cart, 2 MB, Buildroot nommu patch):
  https://cakehonolulu.github.io/linux-for-jaguar/ and https://github.com/cakehonolulu/linux_ports/tree/atari/jaguar
- Buildroot m68k no-MMU commit (linuxmd, May 2026):
  https://github.com/buildroot/buildroot/commit/e5c7b43494c4d6aa57c6ef314bd4e636aacc14fc
- mattarroz/linux-m68k-atarinommu (2016, Linux 4.8-rc3, stalled): https://github.com/mattarroz/linux-m68k-atarinommu
  and GitLab wiki: https://ford.biologie.hu-berlin.de/matze/linux-m68k-atarinommu/-/wikis/home
- Atari-Forum "NoMMU Linux on ROM" (c. 2016): https://www.atari-forum.com/viewtopic.php?t=30308
- linux-m68k 2011 thread "Support for MMU-less Atari ST" (Geert Uytterhoeven, Greg Ungerer; not
  readable from here, 403): https://lore.kernel.org/all/20110602191601.GA2037@matze-K8NF4G-SATA2/t/
- linux-m68k FAQ on MMU requirement: http://www.linux-m68k.org/faq/reqs.html
- debian-68k, Debian on CT60 (MMU Linux, July 2026): https://lists.debian.org/debian-68k/2026/07/msg00017.html
- Vault (sources consulted): `<vault_root>/wiki/Atari ST Networking.md` (EtherNE / NE2000),
  `<vault_root>/wiki/Atari ST Hardware Hacking.md` (ZKBD, Mega ST fleet, Raven),
  `<vault_root>/wiki/Amiga UNIX (Amix).md` (closest analogue; AI-changed economics of a
  dead-Unix port), `<vault_root>/wiki/EmuTOS.md`, `<vault_root>/wiki/pTOS.md`,
  `<vault_root>/wiki/Nerves Hardware Starter Kit.md`,
  `<vault_root>/raw/derose-wilson-2026-can-it-run-nerves-unsupported-hardware.md`.
  The vault has no note on uClinux, Mackerel, nugget-linux or Linux/m68k.

## 2026-12-03: Hatari headless loop verified on the dev server

Hatari 2.6.1 (Debian, `+dfsg`, ships **no TOS image**; EmuTOS 1.4 `etos256uk.img` fetched from
SourceForge, 256k build for ST/STe/Mega STE). With `SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy`
and no display, `--machine megaste --cpuclock 16 --memsize 4 --monitor mono --tos etos256uk.img
--harddrive <dir> --natfeats on --fast-forward on --run-vbls 300` boots EmuTOS in 0.3 s wall
clock. Verified: `--conout 2` copies the TOS console to stdout; `--parse` runs debugger scripts;
a conditional breakpoint `b VBL > 280 :once :file shot.txt` with `screenshot shots/boot.png`
produces a 640x400 PNG of the mono screen; `--log-file` captures bus-error warnings. The debugger
also has `loadbin`, `memdump`, `symbols`, `profile` and `trace`. Hatari's `NF_CONFIG not
available` line confirms NatFeats is on. `hatari-prg-args` (shipped) passes a command line to
an autostarted program. Remaining to verify once a program exists: `--auto` of a TTP from the
GEMDOS drive, NatFeats stderr output from 68k code, `--acsi` with an Atari-partitioned image
(`atari-hd-image` is shipped for creating one).

## 2026-12-03: Vault now covers the Linux side; dadhacker article assessed

`vault_root` re-pointed to `/home/udos/Documents/Obsidian/Knowledge`. The vault gained three pages
today: `<vault_root>/wiki/Nugget Linux.md`, `<vault_root>/wiki/Mackerel-68k.md` and
`<vault_root>/wiki/Atari ST Unix (Mega ST MMU).md` (from
`<vault_root>/raw/dadhacker-2011-how-the-atari-st-almost-had-real-unix.md`, "How the Atari ST
almost had Real Unix", dadhacker.com, 2011-01-17, signed "landon").

**What the dadhacker article gives this project:**

- Not a loader or TOS reference. It is a memoir about Atari's ~1986 AT&T Unix licence and a
  relocation-by-address-substitution plus zeros-or-ones bounds scheme designed to fit in one
  gate delay of the ST memory controller.
- It confirms the architectural premise from the other side: the 68000 cannot restart a faulted
  instruction, so even with an MMU chip there is no demand paging (Sun needed extra hardware).
  "Do without, in software" (uClinux no-MMU) is the only route on this CPU. The vault page frames
  Atari ST Unix / Amix / Nugget as the three answers to the same constraint.
- Its process-layout argument (power-of-two tiling, physical copying on growth) is the same
  cost the no-MMU allocator pays today, and feeds the open memory question.
- **Side quest, out of scope:** John Horton reportedly built the relocation/bounds hardware into
  the Mega ST memory controller; undocumented, never used. Whether it exists, whether the Mega
  STE's GSTMCU inherited it, and whether a no-MMU kernel could use it for user-process
  protection are open. Place to look: the Profibuch appendices and Christian Zietz's recovered
  ASIC schematics (chzsoft.de/asic-web). Linux has no base-and-bounds framework, so even a
  positive answer changes nothing for the boot goal.

**Data point for the memory question** (from the Nugget page): on the 4 MB Mac Plus, OS plus RAM
disk take roughly half and about 1.2 MB stays free, and the project merges most applications
into one binary because it needs contiguous memory. An ACSI root instead of a RAM disk should
leave this project more headroom than Nugget has, which is the hypothesis the first Hatari boot
measurement tests.

## 2026-12-03: Subagent stance review

Two fresh-context reviewers, each given only this file, 200–250 words, at promotion (both items
Must Have).

### Future-self in six months

Critique: (1) "see Linux boot on an ST" is not a done-criterion (Hatari or Mega STE? banner or
shell on fbcon from ACSI?); no milestone list exists although decision 4 refers to one; "usability
floor" undefined. (2) Decision 5 has no upstreaming trigger, no date, and no record of which
mackerel/nugget commit is pinned. (3) Decision 3 presents "ext2 or FAT" as decided; it is not,
and the RAM-disk-vs-partition rationale only appears as a late hypothesis. (4) Decision 1 does
not say why Buildroot proper was not chosen now. (5) Decision 6 treats nfcon-on-Hatari as decided
while the verification section lists it unverified. (6) Open questions have no dates or
decide-by triggers; the Hatari/TOS one is answered but not marked resolved. (7) "Agreed in
sparring" never says where the record is. (8) Vault path form changed mid-file.

Response: **accepted, all eight.** (1) resolved by the acceptance criteria written at promotion
(initiative: fbcon shell on Hatari and on the Mega STE, ACSI root, one-command build, 8 MHz
boots); "usability floor" means "the speed the maintainer is willing to type at", not a metric.
(2) the backlog file will record the pinned mackerel commit (nugget pins `4fa7985a3`, the 7.3.5
baseline) and name the trigger: upstream only if the ST layer stops applying to a mackerel rebase
or someone else wants it. (3) ext2 vs FAT is an open question, decided by whichever the no-MMU
kernel mounts first with least code; recorded as such. (4) Buildroot not now because nugget's
crosstool-ng + script already produces the artefacts and Buildroot's m68k nommu support is one
commit old. (5) nfcon is a plan until the first code item proves it; the reviewer below says
NF_STDERR is implemented in Hatari. (6)–(8) fixed in the backlog write-up: dated open questions,
the Hatari question marked resolved, sparring record is this file, paths normalised to
`<vault_root>/wiki/...`.

### Domain canonicality (linux-m68k / ST scene)

Critique, most important first:

1. **"Mainline has both drivers" for ACSI is false.** `atari_scsi.c` is the NCR5380 driver for
   TT/Falcon SCSI and never touched the ACSI port. The ACSI block driver `drivers/block/acsi.c`
   was removed in the 2.6.22 cycle (2007). An ACSI host driver must be written (or 2.6.21's
   resurrected onto the modern block/SCSI layers), sharing the ST DMA chip and the MFP GPIP5
   interrupt with the FDC via `stdma.c`. Biggest hidden cost in the plan.
2. **Two boot ABIs conflated.** `bootstra.tos` builds a `struct bootinfo` chain after `_end`
   (BI_MACHTYPE, BI_MEMCHUNK, BI_COMMAND_LINE, BI_ATARI_MCH_*), parsed by `setup_mm.c`. A no-MMU
   kernel uses `setup_no.c`: `_rambase`/`_ramend` from CONFIG_RAMBASE/RAMSIZE and the command line
   from CONFIG_BOOTPARAM or a u-boot-style register handoff. "The kernel's Atari boot-info code"
   does not exist in a nommu build; choose one.
3. **`CONFIG_ATARI`, NATFEAT, FB_ATARI and atakbd all depend on MMU** through ATARI. atafb,
   atakeyb and ataints are portable in principle, but Kconfig and `config_atari()` must be
   decoupled from `setup_mm` the Mackerel way; the open question undersells this.
4. **HBL interrupt storm.** Generic m68k `local_irq_enable` drops IPL to 0; only
   `MACH_ATARI_ONLY` sets `ALLOWINT ~0x500` to keep the level-2 HSYNC masked. A nommu build without
   it takes ~15 kHz spurious autovector-2 interrupts.
5. **Loader.** GEMDOS loads the TTP into the TPA just above `_membot`, overlapping any low link
   address; bootstra copies via a stub relocated to the top of RAM. Same here, with
   `move #$2700,sr`, MFP IERA/IERB cleared and DMA idle. Mega STE cache flush: write-through, DMA
   not snooped, *unverified*.
6. **Right as written:** uClibc-ng + elf2flt (musl has no m68k nommu/FDPIC); vfork only;
   $FFFF8E21 bits 0/1 for 16 MHz and cache; Hatari NatFeats (NF_STDERR implemented, detection
   uses an `__ex_table` fixup, fine on a 68000); 128 KB cartridge; 720 KB floppy; NE2000 via
   timer D.

Response: **accepted, all six.** Point 1 is load-bearing: decision 3 was made on a false premise.
Consequence, to be settled with the maintainer before the move: ACSI becomes its own code item
("ACSI host driver on the ST DMA chip, polled first, stdma-shared later"; EmuTOS's ACSI code and
the 2.6.21 `acsi.c` are the references), and the first milestones run from an initramfs so that
nothing waits on it. Point 2 becomes a design decision in the loader item (recommendation:
`setup_no.c` conventions, RAM size and command line handed over in registers or at a fixed
address, no bootinfo chain). Points 3–5 go into the first-boot and loader items as explicit
tasks. Point 5's cache question is an open question on the Mega STE acceptance run.

## 2026-12-03: Promoted to backlog

Promoted as the umbrella initiative after the Socratic and adversarial rounds above and the two
stance reviews. Four code items were split out at the same time and carry the actual work:

| Item | Does | Depends on |
| --- | --- | --- |
| `first_boot_hatari_natfeats` | Atari ST platform in the no-MMU tree; kernel banner on the host via NatFeats; footprint measured | — |
| `ttp_kernel_loader` | the TOS-side `.TTP` that loads the kernel, hands over RAM size and command line, and jumps | first boot |
| `acsi_host_driver` | ACSI host driver on the ST DMA chip (there is none in mainline since 2007) | first boot |
| `tos_installer` | TOS program that partitions an ACSI device and deploys kernel, loader and root | loader, ACSI driver |

Decisions this promotion fixes that the reviews found unrecorded:

- **Pinned base**: nugget-linux builds on `crmaykish/mackerel-linux` commit `4fa7985a3` ("Linux 7.3.5
  baseline"). The first boot item records the exact commit it starts from.
- **Upstreaming trigger**: only if the ST layer stops applying cleanly to a mackerel rebase, or
  someone outside asks for it. Not before.
- **Root filesystem type** is undecided between ext2 and FAT; the ACSI driver item picks whichever
  the no-MMU kernel mounts first with the least code, and records why.
- **Boot handoff**: the no-MMU kernel's `setup_no.c` conventions (RAM base and size, command line),
  not a `bootinfo` chain. Decided in the loader item.
- **Why not Buildroot now**: nugget's crosstool-ng plus scripts already produce every artefact;
  Buildroot's m68k no-MMU support is one commit old. Revisit when the build breaks, not before.
- **"Usability floor"** means the speed the maintainer is willing to type at, not a metric.
- **Resolved**: Hatari runs headless with EmuTOS on this machine (section above).
- **Reference material for drivers**: EmuTOS (GPLv2, same licence as the kernel) and **MagiC**
  (complete sources, GPLv3, released 2018; `<vault_root>/wiki/MagiC (Atari OS).md`). The maintainer
  recalls MagiC having stable DMA handling and interleaved floppy / hard disk access on plain STs
  (*unverified*; in MagiC the hard disk driver was a separate program such as HDDRIVER or AHDI,
  so the place to look is MagiC's DMA lock handling and its floppy driver). ⚠ MagiC is GPLv3 and
  the kernel is GPLv2-only: read it for the hardware protocol and timing, do not copy code.

## Acceptance criteria

- A current no-MMU Linux kernel, launched from TOS by a `.TTP` loader with a command line, boots
  to a BusyBox shell on the ST hi-res framebuffer console with working IKBD keyboard input, in
  Hatari (Mega STE, 16 MHz, 4 MB, mono).
- The same build boots the same way on the real Mega STE at 16 MHz.
- The root filesystem is a partition on an ACSI device with an Atari partition table, made with
  TOS tools (typed `LNX`) and populated by the installer from the TOS partition, and survives a
  reboot (a file written before reboot is present after). (Reworded 2026-12-04, see below.)
- A clean checkout builds kernel, loader, userland and boot files with one command; no toolchain,
  kernel, Buildroot or BusyBox is compiled by hand. (Met 2026-12-04: `tools/build-all.sh`.)
- The 8 MHz stock ST configuration in Hatari (`--machine st --cpuclock 8 --memsize 4`) boots to
  the shell, however slowly.

## Out of scope

- Networking (EtherNEC / NetUSBee); own thought when the shell works.
- Anything graphical beyond the text console; colour modes.
- Booting without TOS (floppy boot sector, ROM, partition boot).
- Upstreaming to linux-m68k; see trigger above.
- The Mega ST relocation hardware research: `completed/20261228_mega_st_mmu_relocation_research.md`.

## Open questions (dated)

- 2026-12-03, decide after first boot: does ACSI root + fbcon + MFP fit 4 MB with a usable working
  set? Measured by the first boot item. Determines whether the 8 MHz / 4 MB STFM is a full target.
- 2026-12-03, decide in the ACSI item: ext2 or FAT for the root. **Resolved 2026-12-03: ext2**
  (`completed/20261203_acsi_host_driver.md`, "Decisions"): 16 KB smaller than FAT with its NLS
  tables, no codepage question, permissions and device nodes, `mke2fs -d` builds the image.
- 2026-12-03, decide at the Mega STE acceptance run: cache flush / DMA snooping behaviour on the
  Mega STE (write-through cache, DMA not snooped, unverified).
- 2026-12-03, verify at the Mega STE acceptance run: the ACSI root partition from
  `completed/20261203_acsi_host_driver.md` mounts as root on the real Mega STE with an ACSI2STM or
  UltraSatan (moved out of that item at its activation; the dev server cannot reach the machine).
- 2026-12-03, decide in the first boot item: how much of atafb / atakeyb / ataints moves unchanged
  once `CONFIG_ATARI` is decoupled from MMU.

## 2026-12-03: First boot measured (answers the first open question's data part)

From `completed/20261203_first_boot_hatari_natfeats.md`: the no-MMU kernel with NatFeats console
only, no block layer, no VT, no network, is 956 KB on disk (`vmlinux.bin`), 982 KB resident with
bss, and leaves **2764 KB free after init** of the 4064 KB the kernel sees on the Mega STE 4 MB
configuration (`MemTotal` 3064 KB; the rest is the kernel and the reserved low RAM). Boot to a
running `/init` takes 4-7 s of emulated 16 MHz time. fbcon + atafb and block + filesystem + ACSI
still have to come out of those 2.7 MB; the decision on the 8 MHz / 4 MB STFM stays open until
the fbcon milestone adds its numbers.

Two platform facts found on the way that later items depend on: the kernel must be compiled with
the uClinux toolchain (Debian's m68k gcc ignores `-mstrict-align`, see the item), and the tick
runs at HZ=50 because HZ=100 saturated the CPU (a tick is ~165k cycles before the fast 64-bit
helpers; `__muldi3` 16 % of all cycles). Resolved: `arch/m68k/atari/` does not move unchanged
to no-MMU; `ataints.c` depends on the MMU-only `kernel/ints.c`, so the ST platform has its own
dispatch, with the same irq numbering.

## 2026-12-03: Loader done, handoff decided

`completed/20261203_ttp_kernel_loader.md`: `LINUX.TTP` boots the kernel from a GEMDOS drive and
from an ACSI image's FAT partition in Hatari, on the Mega STE and the 8 MHz ST configurations,
and refuses 2 MB. The "Loader details" open question from the initial thought is resolved:
supervisor mode via `Super(0)`, TOS's low RAM left alone (the kernel starts at 0x1000, above the
system variables), `phystop` and the command line handed over in a block pointed to by `a0` with
`d0 = "STLX"`, documented in `docs/boot-handoff.md`; no `bootinfo` chain. One kernel now runs on
ST, STE and Mega STE: the loader's `cpu=`/`cache=` options set $FFFF8E21, not the kernel. The
Mega STE cache flush question stays open for the real-hardware run. Next items: the ACSI host
driver (`completed/20261203_acsi_host_driver.md`) and the fbcon milestone.

## 2026-12-03: ACSI root works, the disk's footprint measured

`completed/20261203_acsi_host_driver.md`: a polled bio-based ACSI driver (2.8 KB), the Atari
partition parser and ext2 mount a root partition from a Hatari `--acsi` image; a file written
survives the reboot; a 1 MB sequential read runs at 396 KB/s on the Mega STE at 16 MHz with
cache (226 KB/s at 8 MHz), and that number is CPU time in the block and page-cache path, not the
bus (the 16 ACSI commands take 16 ms). Second data point for the first open question: the disk
costs **189 KB of image** (`vmlinux.bin` 1143 KB) and **356 KB of slab at boot** (576 KB against
220 KB); free before init is 2204 KB (was 2740), `MemAvailable` with the root mounted and a libc
program running 1640 KB. fbcon + atafb still come on top. Two measurement notes: EmuTOS leaves
the Mega STE at 8 MHz, so emulated-time numbers need the loader's `cpu=16 cache=on`; and Hatari
flushes the Mega STE cache on every ACSI DMA, a hint for the still-open real-hardware question.
Real-hardware verification of the ACSI root is listed above for the Mega STE acceptance run.


## 2026-12-03: fbcon item promoted; console scope revised

`completed/20261203_fbcon_st_console.md` carries decision 4 (the fifth code item; the first three
are completed, `tos_installer` waits). Decided in its sparring, recorded here because they touch
this initiative:

- **Colour modes** were "later if ever" and out of scope. Revised: the first console is ST hi-res
  mono only, but ST medium resolution (640x200, 4 colours) becomes its own follow-up item,
  `thoughts/20261203_st_medium_res_console.md`, because the "8 MHz stock ST boots" criterion is
  mono-only in practice and the STF audience sits on colour monitors. The console driver is shaped
  for it. Low resolution stays out.
- **BusyBox** is its own item, `completed/20261204_busybox_userland.md`; the "BusyBox shell on the
  fbcon" criterion is met by the console item plus that one. The 4 MB open question gets the
  kernel-side numbers from the console item and the shell's resident size from the BusyBox item;
  a decision on the 8 MHz / 4 MB STFM is proposed only when the numbers settle it.
- **Keymap**: the kernel's US default; the German layout is `loadkeys` from user space (BusyBox).
- `thoughts/20261203_screen_marker_on_real_hardware.md` (pruned) was folded into the console item (the
  early bar in `config_BSP`) and deleted.

## 2026-12-03: Console works, its footprint measured, the 8 MHz / 4 MB question proposed

`completed/20261203_fbcon_st_console.md`: the kernel log is on the ST hi-res screen, keys typed on
the IKBD arrive at a tty, verified in Hatari on the Mega STE at 16 MHz, at EmuTOS's 8 MHz and on
the stock ST (`tools/fbcon-test.sh`). Third and last kernel-side data point for the first open
question: the console costs **159 KB of image** (`vmlinux.bin` 1302 KB) and **28 KB of slab**
(604 KB in init); free before init 2012 KB (was 2204); with the ext2 root mounted and a libc
program running, `MemFree` 1740 KB and **`MemAvailable` 1440 KB** (was 1640). Time to init with
the console: 7.8 s at 16 MHz, 12.8 s at 8 MHz, of which the console's drawing is about 1 s.

**Proposal for the 8 MHz / 4 MB STFM** (kernel-side numbers only, as agreed; the BusyBox item adds
the shell's resident size):

- *RAM is not the limit.* 1.4 MB available with ACSI root, ext2, fbcon and the keyboard all
  resident. nugget's BusyBox is one bFLT of a few hundred KB of text plus about 30 KB of data,
  bss and stack per process, so a shell and a few applets leave roughly a megabyte. Unless the
  BusyBox item finds the no-MMU allocator fragmenting that away, the 4 MB machine is a full
  target as far as memory goes.
- *The CPU at 8 MHz is the limit, and it is the tick.* `legacy_timer_tick()` takes 4.3-6.2 ms at
  16 MHz, so 9-12 ms of every 20 at 8 MHz: half the machine before any work is done, and a
  scheduler wakeup is 60k cycles (8 ms at 8 MHz). The 8 MHz STFM boots to init in 12 s and will
  run a shell, slowly; "usability floor" stays the Mega STE at 16 MHz until the tick is cheaper.
  That work is `thoughts/20261203_tick_and_wakeup_cost.md`, and it, not the 4 MB, decides whether
  the STFM is a full target or a "boots a shell" one.

The console item also records what the IKBD taught about this kernel: every MFP source arrives at
CPU level 6, the tick holds that level for up to 6 ms, and the ACIA buffers one byte for 1.3 ms;
the keyboard copes, a future floppy or serial driver on the MFP will meet the same wall.

## 2026-12-03: 8 MHz / 4 MB decision accepted, with nugget's correction

Accepted as proposed above: RAM is not the limit, the tick is; the STFM is a "boots a shell" target
and the usability floor is the 16 MHz Mega STE until the tick is cheaper. The maintainer's question
"why does it work on a Mac Plus" found the two levers in nugget's patch: HZ=25 (their comment puts
a tick at ~40k cycles) and no clocksource (jiffies timekeeping), where we tick at 50 Hz with a
12288 Hz Timer C clocksource. Both are in `thoughts/20261203_tick_and_wakeup_cost.md`, with
`thoughts/20261203_hz25_alternate_timer_c_ticks.md` now ungated by this evidence. The console
item `completed/20261203_fbcon_st_console.md` is done.

## 2026-12-04: BusyBox shell on the console; the RAM side of the first open question closed

`completed/20261204_busybox_userland.md`: BusyBox 1.36.1 with hush and 26 applets (233 KB of text,
one 64 KB block per process) gives a prompt on the ST screen from an ACSI image in Hatari, at
16 MHz and on the 8 MHz ST, with commands typed on the ST keyboard and their output on
screenshots, and a file written from the shell survives the reboot. Built two ways and measured
by a rule fixed before the numbers: BusyBox in an initramfs with its text mapped in place and
shared (the ACSI partition mounted on `/root`), or BusyBox on the ext2 partition with its text
copied per process (what this kernel does with a flat binary from ext2). **RAM: with the shell
idle after ten commands, `MemAvailable` is 1140 KB (initramfs) or 1096 KB (ext2), `MemFree`
1424 or 1212 KB, the largest free block 1 MB on both, and no exec failed**: a shell plus its
applets leave about a megabyte, so the RAM side of the 8 MHz / 4 MB question is closed as
decided above, RAM is not the limit. The limits are time: an exec costs 0.74 s at 16 MHz and
about 2 s at 8 MHz on both roots (not the text copy), and **a line drawn on the console from
user space costs 0.34 s at 16 MHz, 0.7 s at 8 MHz** (fbcon's cell-compare scroll handing the
driver a thousand small moves; the console item's 9 ms a line measured a replayed boot log, not
live drawing), so `ls -l /` is 5.4 s at 16 MHz and 12.3 s at 8 MHz. Three thoughts hold the
levers: `thoughts/20261203_tick_and_wakeup_cost.md`, `thoughts/20261203_console_output_cost.md`,
`thoughts/20261203_exec_and_shell_command_cost.md`. The root decision between the two shapes
(by the rule the initramfs, by 44 KB and 0.46 s; the ext2 root boots 5-10 s faster and keeps the
third criterion as written) is the maintainer's at the item's close-out; if the initramfs wins,
this initiative's third criterion and the installer's second get a dated revision then.

Decided at the BusyBox item's close-out: both root shapes stay first-class and
`completed/20261204_tos_installer.md` picks the one it writes to the disk; the third criterion is
reworded there if the initramfs shape is chosen.

## 2026-12-04: Installer done; the third criterion reworded, the fourth met

`completed/20261204_tos_installer.md` (completed today) decided the root shape and the install
path, and this section records what that does to the contract here.

**Root shape: the ext2 root** (BusyBox on the partition, `userland/stlxinit.c` as init), as the
third criterion always said. The initramfs shape stays buildable (`tools/mkroot.sh -x`) as the
measured alternative, no longer tested.

**Third criterion reworded.** The TOS-side installer that partitions a device is dead: a stock ST
has one ACSI unit and it holds TOS, so TOS tools own the disk layout and the file transport, and
a Linux-side installer (`INSTALL.CPI`, booted through `LINUX.TTP`) populates the partition they
made. The criterion now reads: *"The root filesystem is a partition on an ACSI device with an
Atari partition table, made with TOS tools (typed `LNX`) and populated by the installer from the
TOS partition, and survives a reboot (a file written before reboot is present after)."* Verified
in Hatari by `tools/install-test.sh` (install, second and third boot); the real-disk half is the
Mega STE acceptance run, as before.

**Fourth criterion met** by `tools/build-all.sh`: from a clean checkout (container image and
toolchain volume present, `docker/README.md`), one command runs fetch, kernel, loader, user
space, BusyBox twice, the root and `ROOT.TGZ`, `INSTALL.CPI`, `README.TXT` and `disk.img` into
`build/release/`, and stops at the first failing step. Nothing is compiled by hand.

The live criteria below are updated accordingly; the originals remain in git.
