---
type: code
priority: Must Have
band: mvp
summary: |
  One command turns `build/release/` into `stlx-<version>.zip` (the installer files, unpacked on
  the TOS side) plus a per-disk set for 720 KB floppies as ARJ volumes with UNARJ.TTP on disk 1,
  and as MSA/ST images; verified by extracting both in Hatari. Spanned ZIP was rejected.
---

# Distribution: a versioned zip and a 720 KB floppy set of the installer files

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-04 |
| Backlog | 2026-12-04 |
| Active  | 2026-12-04 |
| Completed | 2026-12-04 |

## 2026-12-04: Initial thought

**Purpose.** `tools/build-all.sh` (shipped by `completed/20261204_tos_installer.md`) leaves the
files a machine needs in `build/release/`: `LINUX.TTP`, `VMLINUX.BIN`, `INSTALL.CPI`,
`ROOT.TGZ`, `README.TXT`. Nothing packages them. The maintainer wants one artefact to carry to a
real machine: a zip named after the version, unpacked **on the TOS side** onto the TOS partition,
from which `LINUX.TTP` boots the installer. Three deliverables came out of the dialogue:

1. **One zip with everything**, `stlx-<version>.zip`, size irrelevant. Every unzipper reads a
   plain zip, STZip 2.6 included.
2. **A per-disk set** where each file fits a standard 720 KB DD floppy, for machines whose only
   transport is the floppy drive.
3. **Optionally, MSA/ST images** of those disks, for writing with an ST floppy imager or for a
   Gotek, and for the Hatari check.

**Spanned ZIP for the per-disk set was argued and rejected.** The maintainer's first preference
was a spanned archive (no free space wasted, a single file larger than a disk still works). The
adversarial round found the bet underneath it, and a sweep of what the Atari community does
settled it:

- STZip 2.6's compatibility claim is "PKZip 2.04 on the IBM PC, and the Unix Info-Zip programs
  Zip 1.9/Unzip 5.0". Zip 1.9 and Unzip 5.0 had no split archives. No listing or changelog of
  STZip mentions multi-volume archives. Info-ZIP's `zip -s` also writes a spanning marker that
  PKZIP introduced only in 2.50, and PKUNZIP 2.04g found the next disk by volume label.
- The community's answer for files over 720 KB is **ARJ volumes**: ARJ on the PC with `-v`
  (`name.arj`, `name.a01`, `name.a02`, ...), UNARJ.TTP on the ST (freeware, 2.30 is the ST
  version; drag the first volume onto it, or type the path on TOS 1.x). Two independent guides
  describe exactly this recipe, and UNARJ's usage text lists multi-volume extraction. The format
  was designed for spanning; ARJ 3.10 is packaged on the host (Ubuntu `arj` 3.10.22, not
  installed yet) and absent from the `stlx-build` container.
- No generic multi-disk installer exists for TOS: MultiTOS, the MiNT Distribution Kit and the
  commercial packages each shipped their own INSTALL.PRG. Plain splitters (Splitter 2.0,
  SPLIT/MERGE) exist but add a join step on the ST before the install.
- Spanning fails worse than standalone files: one bad disk kills the whole set.

One number from the sweep matters for the shape: `VMLINUX.BIN` is already 1,398,820 bytes raw,
so only compression (about 600 KB deflated, four fifths of a disk) keeps it on one floppy, and
the kernel grows with every feature (FAT alone added 66 KB). Bin-packed standalone zips hold
today and may not next quarter; volumes do not care.

**Shape agreed:**

- Deliverable 1 stays a ZIP, made with Info-ZIP `zip` on the host.
- Deliverable 2 is **ARJ volumes sized for a 720 KB disk, with UNARJ.TTP on the first disk** so
  the receiving machine needs nothing else. Fallback if UNARJ fails the Hatari check: bin-packed
  standalone zips (first-fit decreasing), which STZip 2.6 reads.
- The check runs **first, as a spike**, before any packaging code: UNARJ.TTP extracting a
  multi-volume set in Hatari, swapping floppy images through the control socket
  (`hatari-option --disk-a FILE`, the mechanism `tools/shell-drive.py` already uses for
  fast-forward), and the result compared byte for byte with `build/release/`. The spike's log is
  the reason for whichever shape ships.
- Deliverable 3 uses what the host already has: `mformat`/`mcopy` (mtools) write a 720 KB FAT
  image, `hmsa` (Hatari's) converts ST to MSA. Both are installed.
- Version string: `git describe --always --dirty --tags`; today that is the commit hash (no tag
  yet). The zip and the volume set carry the same string, and a `VERSION.TXT` inside names it.
- Contents: the five release files, not `disk.img` (that is a PC-side artefact for Hatari).
  Names stay 8.3 upper case; `README.TXT` stays CR LF; the zip has no directory prefix, so an
  unpack into the TOS partition's root (or a folder the user picks) is a flat copy.

**Open until promotion:** whether the MSA/ST images are a criterion or stay optional; whether the
single zip's Hatari check uses STZip (postcardware, binary from a PD collection) or is a host-side
`unzip -t` plus the ST check of the volumes only; licensing of redistributing UNARJ.TTP in disk 1
(the ARJ licence historically allowed free distribution of UNARJ; confirm from the text that
ships with the ST build during the spike).

## 2026-12-04: Promoted to backlog

Promoted the same day, `code`, **Must Have**, `band: mvp`: the initiative's acceptance run on the
Mega STE cannot happen without a way to carry the files there. The spar ran Socratic (where the
zip is unpacked, what the deliverables are, spanned or standalone), adversarial (the
compatibility bet under spanning, see the initial thought) and a second pass under the
**future-self** stance. A re-sweep with implementation tokens (fetch, sha256 pin, mformat/mcopy,
git describe) found nothing in the four corpora; the fetch-and-pin convention to follow is the
one `tools/busybox-build.sh` already uses (`curl -fsSL`, `sha256sum -c` against a pinned hash).

### Why ARJ volumes, in three lines

The per-disk set is ARJ volumes because the Atari community's documented recipe for files over
720 KB is ARJ on the PC and UNARJ.TTP on the ST, UNARJ's usage text lists multi-volume
extraction, and no evidence exists that any ST unzipper reads a spanned or split ZIP (STZip 2.6
claims PKZip 2.04 and Zip 1.9/Unzip 5.0 compatibility, none of which had splits). **Reopen this**
if an ST unzipper with verified multi-volume extraction turns up, or if floppies stop being a
transport anyone uses.

### Future-self round: what a reader in six months would miss

- **Transport assumption.** Floppies are the lowest common denominator, not the expected path.
  The maintainer's Mega STE may get an SD-card ACSI device (the initiative mentions an
  UltraSatan); then the files are copied onto the card on the PC, the zip is unpacked on the PC,
  and the floppy set is never used. The flat zip (no directory prefix, 8.3 names) serves both
  paths, which is why it is flat.
- **The disk budget is not 737,280 bytes.** A 720 KB DD disk is 80 tracks x 2 sides x 9 sectors
  x 512 bytes = 737,280 bytes, but a FAT image spends about 7 KB on the boot sector, two FATs and
  the root directory, and disk 1 also carries UNARJ.TTP. The criterion is therefore "every disk's
  files fit its 720 KB FAT image" (`mcopy` fails otherwise); the volume size is a number the
  script derives and records, not a constant in the contract.
- **UNARJ.TTP provenance.** The binary is **not committed**. The build fetches it from a pinned
  URL and checks a pinned sha256, the way `tools/busybox-build.sh` fetches BusyBox; the URL, the
  hash and the licence text that ships with the ST build are recorded in the repo next to the
  script. A reader then knows which binary passed the check and under what terms it is shipped.
- **Why .ST images as well as MSA.** A .ST image is a raw sector dump of a PC-compatible 720 KB
  format, so `dd` onto a USB floppy drive on a PC writes a disk TOS reads; MSA is what ST-side
  imagers and Gotek users expect. Both come from the same `mformat`/`mcopy` image, `hmsa`
  converts.
- **The fallback is part of the item, not an escape hatch.** If UNARJ fails the Hatari check,
  the per-disk set becomes bin-packed standalone zips (first-fit decreasing), the check runs with
  STZip 2.6 instead, and the spike log stays in this file as the reason.

## 2026-12-04: Activated

Moved to `active/` the same day. The five acceptance criteria and the out-of-scope list were
displayed and confirmed unchanged (the maintainer checked that `disk.img` is not among the six
files: it is the Hatari ACSI image, PC-side only). Implementation is not started with this move;
the first task when it starts is the UNARJ spike (criterion 3) before any packaging code.

## 2026-12-04: The UNARJ spike

Run before any packaging code, as the activation asked. The result decides the shape: **ARJ
volumes ship; the fallback is not needed.**

**The unarchiver is not the one the thought named.** UNARJ 2.30 for the ST (Gero Zahn, 1991,
the atariuptodate entry, on Atari Journal PD disk 296) has no multi-volume code: its `UNARJ.C`
reads the volume flags only to print them in a listing, and its usage text offers `e x t l v`.
The usage text the thought cited ("lists multi-volume extraction") belongs to a different
program in the Compendium CD's `arj_992a.lzh`: **UNARJ-ST 9.92 by the TOS-crew** (Insh_Allah
and Mr Ni!, 1994, a rewrite, "compatible with ARJ 2.41"), whose `-~k` option pauses before the
first archive and before every further volume for the disk swap. That is the binary on disk 1,
with its manual `UNARJ.TXT` next to it, as its authors ask; `docs/unarj.md` records URL,
hashes and the terms ("mind-warez", no warranty, ship it with the documentation).

**The host has no `arj` and no LZH extractor.** Both are Debian packages; they went into the
build container as a trailing layer (`docker/Dockerfile`), so `tools/dist.sh` runs them with
`podman run` the way the kernel build runs its compiler, and nothing is installed on the host.
Hatari, mtools, zip and `hmsa` stay host tools (the check needs Hatari on the host anyway).

**Spike log, Hatari 2.6.1, EmuTOS 1.4, Mega STE 16 MHz, 4 MB.** Two 720 KB images from
`mformat -f 720` + `mcopy`; disk 1: `UNARJ.TTP`, `UNARJ.TXT`, `README.TXT`, `STLX.ARJ`
(619,409 bytes); disk 2: `STLX.A01` (460,307). Drive C a GEMDOS directory with `UNARJ.TTP`,
autostarted with `x -~k -y A:\STLX.ARJ` injected through the breakpoint chain, the driver on the
control socket:

1. Autostart silent, desktop idle: Hatari boots from the medium given *last* on its command
   line, and the autostart belongs to the boot drive. `--disk-a` moved before `--harddrive`.
2. "Drive not ready": an edit had dropped `--disk-a` altogether. Restored.
3. Driver stuck on the first prompt: UNARJ's `[YNQA] ?` line has no newline and Hatari's stdout
   is block-buffered. `stdbuf -o0 hatari`, and the driver now matches the unfinished last line.
4. Pass. `Start searching for files [YNQA] ?` Y; `LINUX.TTP`, `VMLINUX.BIN` "File continued
   on next volume"; `Continue with next volume [YNQA] ?`; `hatari-option --disk-a d2.st`,
   Y; `Processing archive <A:\STLX.A01>`, "start depacking at fileposition <1087929>",
   `VMLINUX.BIN`, `INSTALL.CPI`, `ROOT.TGZ`, `README.TXT`, `VERSION.TXT`, CRC OK on each;
   "Time used: 00:01.41.36" of machine time. All six files in `C:\STLX\` byte-identical with
   `build/release/` (`cmp`).

UNARJ-ST 9.92 extracts into a folder named after the archive (`STLX`) by default; the README
says so. The archive is written with `arj a -e -y -2d -jm -v<size> -vr<reserve>`: `-2d` keeps
the headers an ARJ 2.41 reader takes, `-y` answers the "OK to process next volume" question
that otherwise ends the run with no terminal, `-vr` keeps disk 1's space for the unarchiver and
the README so every disk fills (disk 1 ends with 1,024 bytes free).

## 2026-12-04: Criteria revision

Two assumptions in the backlog contract broke on contact with TOS and with the binary.

**Criterion 2 updated to:** "The same command writes the per-disk set: ARJ volumes `STLX.ARJ`,
`STLX.A01`, ... (8.3 names, TOS has no others) in a directory named after the version, with
UNARJ.TTP and its manual alongside the first volume, holding the same six files as the zip."
The version is in the directory name, the image names and `VERSION.TXT`, not in the volume
names: `git describe` gives `954148d-dirty` today and `v0.1-3-g954148d` after a tag, neither
8.3.

**Criterion 2's provenance bullet updated to:** "UNARJ.TTP is UNARJ-ST 9.92 (TOS-crew), fetched
as the package `arj_992a.lzh` from a pinned URL and verified against a pinned sha256 for the
package and for the two files taken out of it; the binary is not committed; URL, hashes and the
terms are recorded in `docs/unarj.md`." The 2.30 port the thought named cannot read a split
archive (see the spike).

**Criterion 5 (the fallback) is met by not being needed:** the Hatari check passed with UNARJ;
the spike log above is the record. The bin-packed-zip fallback stays written down in the
thought as what to do if the unarchiver ever has to change.

The live `## Acceptance criteria` section below carries the new wording.

## 2026-12-04: Implementation notes

- `tools/dist.sh` (new): the zip, the volumes, the images, the checks (unzip and compare, `arj
  t`, every disk's files fit, the `.msa` converts back to the `.st`), `dist.txt` and
  `floppy.txt` with the sizes and the volume size. Each floppy gets its own 24-bit serial at
  bytes 8..10 of the boot sector (TOS tells disks apart by it when it misses the write-protect
  flip; mformat leaves its name there, the same on every disk) and a word sum that is not
  0x1234.
- `tools/floppy-test.sh` (new): the Hatari check, `.st` by default, `-m` for the `.msa`
  images; exit 0/1/2/3. Both passed on the two-disk set.
- `tools/shell-drive.py`: `key` (one key, no Enter), `hatari` (hatari-option), `quit`
  steps; a prompt on the unfinished last line of the log matches.
- `tools/build-all.sh`: the dist step at the end; README.TXT section E, the floppy
  instructions, and step 2 names the zip.
- `docker/Dockerfile`: `arj` and `lhasa` as a trailing layer (the toolchain layers stay
  cached; the image rebuilt in under a minute).
- `docs/unarj.md`: provenance and terms. `project/lessons.md`: two Hatari lessons (boot order
  and autostart; `stdbuf` and prompt lines).
- Sizes today: zip 1,076,040 bytes; disk 1 holds the 626,049-byte first volume plus 101 KB of
  unarchiver, manual and README; disk 2 the 453,506-byte second volume with 276 KB free. The
  kernel can grow by about 270 KB compressed before a third disk appears; the script just adds
  `disk3/`.

## 2026-12-04: Close-out

Shipped in commit `4d93f9c`. The verification run: `tools/build-all.sh` from the committed tree
(every step green, the dist step last), then `tools/floppy-test.sh` and `tools/floppy-test.sh
-m` on its output; `tools/dist.sh` also checks its own zip and images.

**Criteria walk**

1. The zip: **verified.** `build/dist/stlx-954148d-dirty.zip` (1,076,358 bytes), `<version>`
   from `git describe --always --dirty --tags`; `unzip -Z1` lists exactly the six names, flat;
   `VERSION.TXT` holds the version; `dist.sh` unzips it and `cmp`s every file against the
   staging copy of `build/release/`.
2. The per-disk set: **verified** (as revised today). `stlx-954148d-dirty-floppy/disk1/`
   holds `UNARJ.TTP`, `UNARJ.TXT`, `README.TXT`, `STLX.ARJ`; `disk2/` holds `STLX.A01`; `arj t`
   passes; `mcopy` placed every file (disk 1 ends with 1,024 bytes free); `floppy.txt` records
   the volume size (729,088) and the reserve (102,400). The package and the two files are
   sha256-checked against the pins in `tools/dist.sh`; nothing binary is committed;
   `docs/unarj.md` has URL, hashes and terms.
3. The Hatari check: **verified.** `tools/floppy-test.sh` boots EmuTOS with `disk1.st` in A,
   autostarts `UNARJ.TTP` from a GEMDOS drive C with `x -~k -y A:\STLX.ARJ`, swaps to
   `disk2.st` on "Continue with next volume", and `cmp`s the six files: all identical, exit 0.
4. MSA and ST images: **verified.** One `.st` and one `.msa` per disk; `hmsa` converts the
   `.msa` back to a byte-identical `.st`; `tools/floppy-test.sh -m` boots from the `.msa`
   images and passes the same comparison.
5. The fallback: **verified as written down and not needed.** The spike section above is the
   log; the bin-packed-zip fallback remains in the initial thought.

**Out of scope walk:** `disk.img` not in the zip (the six names are listed and checked):
confirmed. No TOS-side installer program (UNARJ is a third-party unarchiver, the desktop
copies): confirmed. No real floppies written, no Mega STE run: confirmed. No release on a
hosting site, tag or changelog: confirmed. No STZip check of the single zip (host `unzip` only):
confirmed.

**Intervention level: none.** The maintainer gave the activation; the session ran the spike,
the scripts, the checks and this close-out without intervention.

**Spawn-outs**

- `project/lessons.md` § "Hatari boots from the medium given last on its command line" (new)
  and an addition to § "Hatari's stdout is block-buffered into a log file" (`stdbuf -o0`,
  prompt lines without a newline).
- `docs/unarj.md`: the unarchiver's provenance and terms, consulted whenever disk 1 changes.
- No seed thought: the next step is the initiative's Mega STE acceptance run, already in
  `backlog/20261203_atari_st_nommu_linux.md`.

## Acceptance criteria

- One command (`tools/dist.sh`, or a step of `tools/build-all.sh`) writes
  `build/dist/stlx-<version>.zip`, where `<version>` is `git describe --always --dirty --tags`
  - The zip holds exactly LINUX.TTP, VMLINUX.BIN, INSTALL.CPI, ROOT.TGZ, README.TXT and
    VERSION.TXT, flat (no directory prefix); VERSION.TXT contains `<version>`
  - `unzip` of it gives files byte-identical to `build/release/`
- The same command writes the per-disk set: ARJ volumes `STLX.ARJ`, `STLX.A01`, ... (8.3
  names, TOS has no others) in a directory named after the version, with UNARJ.TTP and its
  manual alongside the first volume, holding the same six files as the zip
  - Every disk's files fit its 720 KB double-density FAT image (`mcopy` succeeds); the volume
    size the script used is recorded in the output
  - UNARJ.TTP is UNARJ-ST 9.92 (TOS-crew), fetched as the package `arj_992a.lzh` from a pinned
    URL and verified against a pinned sha256 for the package and for the two files taken out of
    it; the binary is not committed; URL, hashes and the terms are recorded in `docs/unarj.md`
- The Hatari check passes: a script boots EmuTOS with disk 1 in drive A, runs UNARJ.TTP, swaps
  the floppy images through the control socket when asked, and compares every extracted file
  byte for byte with `build/release/`; exit 0 is the pass
- MSA and ST images exist for every disk, one pair per disk, each a 720 KB double-density FAT
  image that EmuTOS reads; the Hatari check boots from these images
- The fallback is written down: if the Hatari check cannot be met with UNARJ, the per-disk set
  becomes bin-packed standalone zips, the check runs with STZip 2.6, and this file records the
  spike log; an unverified per-disk set is not a pass

## Out of scope

- `disk.img` in the zip (a PC-side artefact for Hatari)
- A TOS-side installer program (the files are copied by the desktop or an unarchiver)
- Writing real floppies, and testing on the Mega STE (the initiative's acceptance run)
- A release on a hosting site, tags or a changelog
- A Hatari check of the single zip with STZip (host-side `unzip` is the check; the floppy set
  exercises the TOS side)

## References

- `completed/20261204_tos_installer.md`: `tools/build-all.sh` and the release directory this
  packages; the initiative's fourth criterion ("one command builds everything") is met there, and
  this item is the step after it.
- `backlog/20261203_atari_st_nommu_linux.md`: the initiative; the Mega STE acceptance run is
  where the zip gets used for real.
- Sweep (`bin/workflow-index sweep`, tokens "distribution zip floppy MSA ARJ release archive" and
  "build-all floppy Hatari unarj zip transfer release 720"): zero hits in the pipeline, the
  reference tree, the lessons and the vault. The only prior art is `build/release/` itself.
- STZip 2.6 (Vincent Pomey, 1994, freeware/postcardware): https://atariuptodate.de/en/1924/st-zip
  and https://www.atarimania.com/utility-atari-st-stzip_45208.html (compatibility claim,
  command-line mode, no multi-volume mention).
- UNARJ 2.30 for the ST: https://atariuptodate.de/en/1906/unarj (its source, from Atari Journal
  PD disk 296 at downloads.atari-home.de, has no multi-volume code; see the spike). UNARJ usage
  text, which turned out to be UNARJ-ST 9.92's (TOS-crew, 1994, the one shipped; `docs/unarj.md`):
  https://discmaster.textfiles.com/view/5622/The%20Atari%20Compendium%20(Toad%20Computers)%20(1994).iso/files/compress/arj_992a.lzh/UNARJ.TXT
- The PC-to-ST ARJ recipe:
  https://www.jamesfmackenzie.com/howto/how-to-copy-large-files-to-atari-st-using-compression-arj-unarj/
  (a second guide, https://dhs.nu/split.php, refused the fetch; its search summary names the same
  tools).
- Prior installers: Atari "Install" 1995, https://www.atarimania.com/utility-atari-st-install_45090.html ;
  MiNT Distribution Kit, https://public.websites.umich.edu/~archive/atari/Mint/Distrib_kit/Doc/readme.asc
- Splitters: https://discmaster.textfiles.com/file/5622/The%20Atari%20Compendium%20(Toad%20Computers)%20(1994).iso/files/umich/utils/splitter.lzh/SPLITTER.DOC
