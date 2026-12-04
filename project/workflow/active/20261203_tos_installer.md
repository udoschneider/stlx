---
type: code
priority: Must Have
band: mvp
depends_on: [ttp_kernel_loader, acsi_host_driver, busybox_userland]
---

# Installer: populate a TOS-made partition from Linux, and the one-command build

(Until 2026-12-04: "TOS-side installer: partition an ACSI device and deploy the system"; the
filename keeps the old slug. The re-spar of 2026-12-04 and its criteria revision supersede the
"Split out of the initiative" design notes and the original criteria below them.)

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |
| Backlog | 2026-12-03 |
| Active  | 2026-12-04 |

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

## 2026-12-04: Re-spar: a Linux-side installer that populates a TOS-made partition

The item was written before the ACSI driver, `tools/mkacsi-image.sh` and the shell existed.
Sweep: nothing settled in `project/reference/`; the vault's CHZPart note is a seed and its
hard-disk-driver page is about MagiC's DMA; the pipeline holds the image tool (the host already
writes the AHDI root sector, the FAT boot partition and the ext2 root) and the BusyBox item's
two root shapes. Three Socratic questions, two adversarial, maintainer's answers as decisions.

**Socratic.**

1. *Who is this for.* Offered: SD-card users (the image is the installer, dropped the TOS
   program), a real-disk user without a PC (TOS-side ACSI code), or a Linux-side installer on the
   ST. **Decision: a Linux-side installer**, booted through `LINUX.TTP` with an install initramfs,
   using the kernel's own ACSI driver and BusyBox.
2. *One device, chicken and egg, floppies* (the maintainer's counter). A stock ST has one ACSI
   unit and it holds TOS; a 720 KB floppy holds neither the kernel nor a root, and streaming a
   tarball from floppies under Linux needs a WD1772 driver on the DMA chip the ACSI driver holds.
   **Decision: TOS owns the disk layout and the file transport, Linux writes only its own
   partition in place.** The user makes a free partition with a TOS partitioner (CHZPart,
   HDDRIVER, ICD), copies the files onto the TOS partition by whatever TOS reads (floppies, card
   readers), starts `LINUX.TTP` from there; the installer writes the Linux partition of the same
   disk. Floppy support buys nothing here (a machine without a disk has nowhere to install to)
   and is not an item. On ACSI2STM / UltraSatan, writing `disk.img` to the card on a PC stays
   the straight path and is documented beside it.
3. *How the payload gets in.* FAT is not in the kernel today (ext2 only); the ACSI item measured
   MS-DOS FAT plus NLS at +16 KB. Offered: FAT read in the kernel and streaming from the TOS
   partition, or the payload inside the install initramfs through `initrd=` (no kernel change,
   about 1 MB of RAM during unpacking). **Decision: FAT read in the kernel.** The maintainer's
   second counter: not `dd` of a fixed-size image, since ext2 cannot be grown on the ST and the
   partition size is the user's; **`mkfs.ext2` on the ST and a root tarball unpacked into it**
   (BusyBox `mkfs.ext2`, `tar`, `gunzip`), any partition size, a label set. Consequences: the
   installer gets its own BusyBox build from a second fragment layered on the base (the runtime
   shell does not carry 30 KB of installer applets in every process); the root tarball is made
   on the host by Python's `tarfile`, which writes device nodes without root; the TOS partition
   is mounted read-only and never written.
4. *Choosing the target.* **Decision: list, ask, refuse a signature.** The installer prints the
   disk's AHDI table (id, size, TOS / Linux / empty; the kernel exposes sizes only, so a small
   helper reads the root sector), asks for the partition number on the console, refuses a
   partition whose first blocks carry an ext2 or FAT signature unless the user types `yes`;
   `install=acsi0p2 force` on the kernel command line (passed to init's environment) answers
   both for the unattended Hatari test.

**Adversarial.**

1. *Root shape* (deferred here by the BusyBox item). With mkfs plus tar both shapes install the
   same way; keeping both doubles inits, tests and docs for 44 KB. **Decision: the ext2 root**:
   root on the partition as the initiative says, 5 s faster to boot at 16 MHz and 10 s at 8 MHz
   than reading a 260 KB initrd through TOS's FAT code, `stlxinit` stays. The initramfs shape
   stays buildable (`tools/mkroot.sh -x`) as the measured alternative, no longer tested.
2. *Scope.* The first criterion as written (the installer partitions and copies the TOS files)
   is dead. **Decision: this item owns the one-command build** (the initiative's fourth
   criterion: one script runs fetch, kernel, loader, BusyBox twice, roots, installer and image
   into a release directory with a README) **and rewords the initiative's third criterion** to a
   partition made with TOS tools and populated by the installer, in a dated section there.

Settled without a question: the Hatari test needs an image with the TOS partition holding the
release files and a blank `LNX` partition (`tools/mkacsi-image.sh` grows an option to leave the
root partition empty), boots the installer with `install=acsi0p2 force`, then boots `LINUX.TTP`
from the same image with `root=/dev/acsi0p2` into the shell check; the interactive path (list,
number, `yes`) is typed through `tools/shell-drive.py` once. What Hatari never exercises is a
TOS partitioner's table; the AHDI layout our tool writes is the one TOS tools write, and a CHZPart
run in Hatari is a manual check at most, out of scope.

## 2026-12-04: Subagent stance review

Three fresh-context reviewers, each given only this file, at most 250 words: on-call (what goes
wrong on a user's only disk), domain canonicality (AHDI, TOS partitioners, FAT, BusyBox), future-self.
Claims checked against the tree before each response.

### On-call / operations

Critique, most dangerous first: (1) a wrong target has no undo; `mkfs.ext2` on the TOS partition
destroys the only copy of TOS, kernel and installer, and "refuse a signature unless `yes`" is too
weak: refuse any partition whose id is not LNX outright, `force` may skip the prompt, never the
type check; print id, start and size from the helper's table and from the kernel's `acsi0pN` and
refuse on a mismatch, since ICD tables and XGM chains are numbered differently by different
parsers. (2) Refuse a partition whose end exceeds the device size the kernel reports. (3) Power
loss mid-tar leaves a valid ext2 with half a root that panics at boot with no clue: write a
marker last after `sync`, say "do not power off" before and "safe" after, offer to redo an ext2
without the marker. (4) BusyBox `mkfs.ext2` features the kernel's ext2 may lack: unmount, remount,
stat the init, then report success. (5) `force` leakage: a Hatari command line copied onto real
hardware wipes silently; print the target and a countdown even under force. (6) The screen is
the only console: on error drop to a shell, never reboot; write `install.log` into the new root.
(7) The criteria are stale and test no refusal path.

Response: **accepted, all seven.** (1) The id gate is primary: LNX (or RAW) required, `force`
cannot bypass it; the helper replicates `block/partitions/atari.c`'s walk so its numbering is
the kernel's by construction (sysfs is off, so there is no `/sys/block` start to cross-check;
sizes in `/proc/partitions` are compared instead, and a mismatch refuses). (2) accepted. (3)
`/etc/stlx-installed` written last, the messages as said, the rerun offer. (4) the installer
unmounts, remounts and stats `/init` before "done" (BusyBox 1.36.1's `mkfs.ext2` writes
`filetype` and `dir_index` only, which this ext2 reads, per the domain review). (5) target, id
and a 5 s countdown printed on every path. (6) errors drop to the shell; `install.log` written.
(7) the criteria below carry the refusal paths and the rerun.

### Domain canonicality (AHDI, TOS, FAT, BusyBox)

Critique: (1) criteria and out-of-scope contradict the re-spar. (2) The helper must match
`atari.c`: Linux ignores primary ids beyond the five it accepts, walks XGM chains in place, reads
ICD entries (offset 0x156) only without XGM and when the first ICD id is accepted; HDDRIVER writes
XGM, ICD tools ICD; the Hatari image exercises neither; do not reimplement the numbering,
compare starts via sysfs. (3) TOS boot sectors have no 0x55AA and no jump: detect FAT by BPB
fields; Linux picks FAT12 when clusters are 4084 or fewer while TOS treats a GEM/BGM partition as
FAT16, so a small TOS partition reads as garbage: document a minimum size; Linux also rejects
media bytes outside 0xF0 / 0xF8-0xFF, check what HDX and CHZPart write. (4) Refuse by id too.
(5) `force` is not an environment variable: bare words go to init's argv; use `install=acsi0p2,force`.
(6) BusyBox `tar -z` on NOMMU vforks `gunzip` through `BB_EXECVP`; pipe `gunzip -c | tar -x`
in the script. (7) `mkfs.ext2` 1.36.1 is fine: `filetype` and `dir_index`, no `resize_inode`,
`-L`, 4 KB blocks only from 512 MB.

Response: **accepted, 1-6; 7 noted.** (2) Numbering is replicated, not cross-checked by start,
because sysfs is off: the helper is `atari.c`'s loop in user space (GPLv2, adapted), and the test
image gains an XGM chain case so the chain walk is exercised; ICD-format tables stay untested and
are named as such. (3) The install medium's TOS partition must be FAT16 to Linux: 8 MB or more
with AHDI's 1 KB clusters (our `mkacsi-image.sh` recipe makes exactly that); the README says so,
and the installer prints a clear message when the mount fails. The media byte of a real TOS
partition is verified at the Mega STE run, with Hatari's `mkdosfs -A` partition as the tested
case. (5) `install=acsi0p2,force`. (6) `gunzip -c ROOT.TGZ | tar -x`.

### Future-self in six months

Critique: (1) the file is in two states and the newer one is not marked as winning: title, design
notes, criteria and out-of-scope all describe the dead design. (2) A four-line summary is needed
at the top. (3) Unsourced numbers: +16 KB, 30 KB, 44 KB, 5 s / 10 s, 260 KB, 1 MB. (4) Promises
without artifacts: the initiative rewording, the blank-root option, the second fragment, the
helper, the build script, the tarball tool. (5) Open and ownerless: FAT long names and NLS,
`install=` propagation, the ext2 label, the Mega STE as a criterion, the LNX id's source.
(6) Unexplained: AHDI, CHZPart, HDDRIVER, ICD, WD1772, `stlxinit`, `INITRD.CPI`.

Response: **accepted, all six.** (1) The title is renamed with a note, and the criteria revision
below replaces the live criteria and exclusions; the old ones stay in git. (2) The summary is the
note under the title plus the first paragraph of the re-spar. (3) Sources: +16 KB FAT and NLS,
`completed/20261203_acsi_host_driver.md` "Decisions" table; 44 KB, 5.1 s at 16 MHz and 9.8 s at
8 MHz (boot to init 13.2 against 8.1 s and 23.5 against 13.7 s), 260 KB initrd, all
`completed/20261204_busybox_userland.md` "Results"; 30 KB is an estimate for `mkfs.ext2`, `tar`
and `gunzip`, replaced by the build's number; the 1 MB unpack figure is RAM arithmetic
(4 MB minus the 1.3 MB kernel, minus the initrd and its unpacked copy). (4) Names: the initiative
gets its dated section at this item's activation; `tools/mkacsi-image.sh -E` (empty root
partition), `userland/busybox-install.frag`, `userland/acsipart.c` (the table helper),
`tools/build-all.sh`, `tools/mkroot.sh -t` (the tarball, Python `tarfile`), `tools/install-test.sh`.
(5) Short names only (8.3 upper case, `MSDOS_FS` without VFAT; the two NLS tables cp437 and
iso8859-1 are what the ACSI item measured); `install=` reaches init's environment as `key=value`
(`init/main.c`, `unknown_bootoption`); the label is `stlxroot` as the host tool writes; the Mega
STE run stays the initiative's; LNX is the id Linux's parser accepts (`atari.c`) and the one TOS
partitioners offer for Linux. (6) AHDI: Atari's hard disk driver and the name of its partition
table layout (root sector, four 12-byte entries, ids of three letters); CHZPart, HDDRIVER, ICD:
TOS partitioning tools; WD1772: the ST's floppy controller; `stlxinit`: the ext2 root's init
(`userland/stlxinit.c`); `INITRD.CPI`: the initramfs file `LINUX.TTP` hands the kernel.

## 2026-12-04: Criteria revision

The re-spar and the review above change the item from a TOS program that partitions a blank
device into a Linux-side installer that populates a partition TOS tools made, plus the
one-command build. All three original criteria are replaced; the original out-of-scope list
excluded "a Linux-side installer", which is now the design. The live sections below are the
contract; the originals remain in git.

## 2026-12-04: Promoted to active

Activated right after the re-spar; the maintainer confirmed the six criteria and the exclusions
of the criteria revision as the activation contract (one question, "as written"). Starting point:
the completed shell item (`completed/20261204_busybox_userland.md`): BusyBox 1.36.1 built by
`tools/busybox-build.sh` from `userland/busybox.frag`, the ext2 root staged by `tools/mkroot.sh -e`
with `userland/stlxinit.c`, `tools/mkacsi-image.sh` writing the AHDI root sector, the FAT boot
partition and the ext2 root, `tools/shell-test.sh` and `tools/shell-drive.py` for driven runs;
the kernel of patch 0006 (`vmlinux.bin` 1302 KB, ext2 only, no FAT, no sysfs).

Work plan, in order: (1) the kernel: `MSDOS_FS` with `NLS_CODEPAGE_437` and `NLS_ISO8859_1` in
`atarist_defconfig`, the image delta recorded, patches exported; (2) `userland/acsipart.c`, the
AHDI table helper replicating `block/partitions/atari.c`'s walk (flag bit, the five accepted ids,
XGM chains, ICD fallback) and printing id, start, size and a TOS / Linux / empty verdict, checked
against `/proc/partitions`; (3) `userland/busybox-install.frag` layered on the base fragment
(`mkfs.ext2`, `tar`, `gunzip`, `od` or `hexdump`, `mount`, `sync`), built by `tools/busybox-build.sh`
into its own output, and `tools/mkroot.sh -i` staging `INSTALL.CPI` with the install script as
init (list, ask, the id gate that `force` cannot pass, the extent check, the installed-marker
check and redo offer, `mkfs.ext2 -L stlxroot`, `gunzip -c | tar -x`, `install.log`, the marker
last, unmount-remount-stat, the shell on error) and `tools/mkroot.sh -t` writing `ROOT.TGZ` with
Python's `tarfile` (device nodes without root); (4) `tools/mkacsi-image.sh -E` (blank `LNX`
partition) and an XGM-chain layout option for criterion 5; (5) `tools/build-all.sh`: fetch,
kernel, loader, BusyBox twice, roots, tarball, `INSTALL.CPI`, `README.TXT`, `disk.img`, into one
release directory; (6) `tools/install-test.sh`: the unattended install, the second and third
boots through the shell check, the interactive path and each refusal with its exit code, the
TOS-partition checksum, the XGM numbering; (7) the initiative's dated section rewording its
third criterion and marking the fourth met. Commit as you go; export the kernel patches with the
kernel change.

## Acceptance criteria

- `tools/build-all.sh` on a clean checkout (toolchain volume and container present) produces one
  release directory with `LINUX.TTP`, `VMLINUX.BIN`, `INSTALL.CPI` (the install initramfs),
  `ROOT.TGZ` (the ext2 root), `README.TXT` (the install steps in TOS terms) and `disk.img`, and
  exits non-zero if any step fails; nothing is compiled by hand.
- In headless Hatari, from an image whose TOS partition holds the release files and whose second
  partition is a blank `LNX` one, `LINUX.TTP kernel=VMLINUX.BIN initrd=INSTALL.CPI -- ...
  install=acsi0p2,force` formats the partition with ext2, unpacks `ROOT.TGZ`, writes
  `/etc/stlx-installed` last, and prints a line the log can check; a second boot of the same
  image with `root=/dev/acsi0p2` reaches the hush prompt on the screen (`tools/shell-test.sh`'s
  check), and a file written there is present after a third boot.
- The interactive path, typed through the control socket: the installer prints the AHDI table
  (id, start, size, TOS / Linux / empty) and asks; it refuses a partition whose id is not `LNX`
  or `RAW` even with `force`, refuses one that already holds an ext2 with the marker unless the
  user types `yes`, and refuses one whose extent exceeds the device; after an interrupted install
  (ext2 without the marker) it offers to redo; on any error it drops to a shell instead of
  rebooting. Each refusal is a test case with its own exit code in `tools/install-test.sh`.
- The TOS partition is mounted read-only and byte-identical before and after the install
  (checksum of the partition in the image); the kernel gains `MSDOS_FS` and its two NLS tables,
  and the image delta is recorded here.
- A table with an `XGM` extended chain (the layout HDDRIVER writes for more than four partitions)
  is numbered by the installer's helper exactly as the kernel numbers it (`/proc/partitions`),
  verified on a Hatari image built with such a chain.
- The initiative's third criterion is reworded in a dated section there ("a partition made with
  TOS tools and populated by the installer"), and its fourth is marked met by `tools/build-all.sh`.

## Out of scope

- Partitioning from Linux (editing a live AHDI table) and writing the TOS partition (FAT write,
  VFAT long names): TOS tools do that; the installer never writes outside the target partition.
- A floppy driver or a floppy install chain; a TOS-side program that drives the ACSI bus.
- ICD-format partition tables (untested, named); the real Mega STE run (the initiative's
  acceptance run, which also verifies a real TOS partition's BPB and media byte).
- The initramfs root shape (`tools/mkroot.sh -x` stays buildable, no longer tested or installed).
- Resizing, preserving or converting existing partitions; anything graphical.
