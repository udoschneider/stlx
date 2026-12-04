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

## Acceptance criteria

- One command (`tools/dist.sh`, or a step of `tools/build-all.sh`) writes
  `build/dist/stlx-<version>.zip`, where `<version>` is `git describe --always --dirty --tags`
  - The zip holds exactly LINUX.TTP, VMLINUX.BIN, INSTALL.CPI, ROOT.TGZ, README.TXT and
    VERSION.TXT, flat (no directory prefix); VERSION.TXT contains `<version>`
  - `unzip` of it gives files byte-identical to `build/release/`
- The same command writes the per-disk set: ARJ volumes named after the version, and UNARJ.TTP
  alongside the first volume, holding the same six files as the zip
  - Every disk's files fit its 720 KB double-density FAT image (`mcopy` succeeds); the volume
    size the script used is recorded in the output
  - UNARJ.TTP is fetched from a pinned URL and verified against a pinned sha256; the binary is
    not committed; URL, hash and licence text are recorded in the repo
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
- UNARJ 2.30 for the ST: https://atariuptodate.de/en/1906/unarj ; UNARJ usage text:
  https://discmaster.textfiles.com/view/5622/The%20Atari%20Compendium%20(Toad%20Computers)%20(1994).iso/files/compress/arj_992a.lzh/UNARJ.TXT
- The PC-to-ST ARJ recipe:
  https://www.jamesfmackenzie.com/howto/how-to-copy-large-files-to-atari-st-using-compression-arj-unarj/
  (a second guide, https://dhs.nu/split.php, refused the fetch; its search summary names the same
  tools).
- Prior installers: Atari "Install" 1995, https://www.atarimania.com/utility-atari-st-install_45090.html ;
  MiNT Distribution Kit, https://public.websites.umich.edu/~archive/atari/Mint/Distrib_kit/Doc/readme.asc
- Splitters: https://discmaster.textfiles.com/file/5622/The%20Atari%20Compendium%20(Toad%20Computers)%20(1994).iso/files/umich/utils/splitter.lzh/SPLITTER.DOC
