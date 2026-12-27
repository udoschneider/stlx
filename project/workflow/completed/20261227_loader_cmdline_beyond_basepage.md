---
type: code
priority: Must Have
depends_on: [ttp_kernel_loader, tos_installer]
---

# Loader command line beyond the 125-character basepage limit

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |
| Backlog | 2026-12-27 |
| Active  | 2026-12-27 |
| Completed | 2026-12-27 |

## 2026-12-03: Seed from the loader item

`LINUX.TTP` takes its options and the kernel command line from the basepage, which TOS limits to
125 characters plus a length byte; `tools/hatari-ttp-boot.sh` refuses longer lines. Today's lines
are 50 characters. Once the ACSI root (`root=/dev/sda2 rootfstype=ext2 ...`), `cpu=`/`cache=`
and `initrd=` all appear at once that limit is in reach. Two routes: (1) if the basepage line is
empty or names `@FILE`, read the arguments from a text file in the loader's directory, which also
spares the user the desktop dialog on every boot; (2) the ARGV protocol (length byte 127, the
real arguments in the `ARGV=` environment variable), which EmuTOS's desktop and most shells
speak. Decide when a real command line no longer fits; measure first.

## 2026-12-27: The gate fired, from a stricter limit than the basepage

The maintainer typed the README's lines into the desktop's "Open Application" dialog on the Mega
STE and the field stopped at about 53 characters: `kernel=VMLINUX.BIN initrd=INSTALL.CPI --
console=tty0` fits exactly, `cpu=16 cache=on` on top (69) does not, and the boot line of README
step 7 (79) cannot be typed. The Hatari runs never met the dialog because `hatari-prg-args` writes
the basepage directly. So the binding limit is the desktop's field, not TOS's 125 bytes, and route
(2), the ARGV protocol, does not help: the dialog is upstream of both. Route (1), the config file,
stands and has become the mechanism of `thoughts/20261227_loader_tui.md`, which carries the
maintainer's larger picture (menu, timeout, Mega STE switches). The `when-evidence` gate is
removed here; the band stays `later` until the maintainer decides whether the config file goes
ahead of the menu, which the untypeable boot line argues for.

## 2026-12-27: Sparring and promotion

The maintainer opened the round after the Mega STE: "we're hitting a wall here where we can't
provide the ttp long enough options. Let's spar on a boot.init (or similar) file where I can
provide/edit the options from the atari side." Sweep: the two loader thoughts, the lessons on
Hatari autostart, and in the vault the XBoot manual (Nitz 1991, a boot manager with a menu in the
AUTO folder), prior art for `thoughts/20261227_loader_tui.md` rather than for this slice.

Socratic round, the maintainer's answers in order:

1. *One line or named entries?* Single line, the loader's existing syntax.
2. *When is the file read?* Only when nothing is typed; a typed line wins unchanged, so every
   test and README line keeps working.
3. *Where and what name?* `LINUX.CFG` in the loader's folder, found through the current
   directory, which the desktop and EmuCON set to the program's folder. "Same for ROOT.TGZ":
   the loader hands its folder to the kernel and the installer looks there, which folds
   `rejected/20261227_installer_source_search.md` into this item.
4. *Format?* Lines joined with spaces, `#` to end of line is a comment, CR LF from TOS editors
   tolerated; the comments carry the Mega STE line to uncomment.
5. *Shipped how?* Pre-filled: the install line active, the boot line and `cpu=16 cache=on`
   commented out.

Adversarial round:

- *No editor.* A stock TOS, EmuTOS and EmuCON have no text editor and the set ships none, so the
  one edit everyone must make, switching from the install line to the boot line, is the edit the
  user cannot make. Three ways out were put: the installer writes the boot line itself (breaking
  its promise never to write outside the target, so opt-in), pre-fill the boot line and keep the
  install typed (the Mega STE's `cpu=16 cache=on` then only fits EmuCON), or ship an editor.
  Decision: **the installer writes the boot line itself**, after asking; `force` does not
  answer this question, a separate `cfg` word does, so the unattended install still leaves the
  TOS partition untouched.
- *Rewrite or toggle?* Rewriting from a template is predictable and loses the user's edits;
  toggling in place keeps them and is a parser over a file TOS editors wrote. Decision:
  **toggle**, guarded: if the installer does not find a line to comment and a commented `root=`
  line to uncomment, it writes nothing, says so, and prints the line to type.
- *FAT written by Linux on a partition HDDRIVER or ICD made.* The Hatari test writes into a FAT
  our own tool formatted; what TOS makes of a file Linux's FAT code wrote there only the Mega STE
  run can show. The installer writes, syncs, unmounts, mounts again and reads the file back. Filed
  with `thoughts/20261204_real_partitioner_tables.md` as another thing that run collects.

Second pass under a different stance: not run as a separate round. The editor question *was* the
customer-adoption stance, and the maintainer closed the round with "promote and implement".

Type: code. Priority: Must Have, band mvp: without it the boot line of the installed system
cannot be entered on the Mega STE at all (desktop dialog about 53 characters, EmuCON 76, the line
79; the 62-character variant of commit 302c4a2 fits EmuCON only).

## Acceptance criteria

- Started with an empty parameter line, LINUX.TTP reads `LINUX.CFG` from its folder, joins the
  lines with spaces, drops `#` to end of line and tolerates CR LF; the kernel prints the file's
  line as its command line (a Hatari run with an empty basepage line).
  - With no file either, the usage text names `LINUX.CFG` next to the typed form.
- A typed parameter line is used unchanged and the file is not read.
- The loader appends `stlxdir=<folder>` to the kernel command line it hands over, the folder in
  Unix form without the drive (`/STLX`, `/` for the root directory), typed or from the file.
- The installer takes ROOT.TGZ from `stlxdir` on the TOS partition that has it, else from the
  root directory, else from a first-level folder, of any TOS partition, and prints the partition
  and path; more than one candidate lists them and asks, and refuses under `force`.
  - `tools/install-test.sh` passes with the files in `\STLX` and no ROOT.TGZ in the root
    directory.
- After a successful install, when `LINUX.CFG` exists in `stlxdir`, the installer asks whether to
  write the boot line; on yes, or `install=...,cfg`, the line carrying `initrd=` is commented out
  and the commented `root=` line is uncommented with the installed partition; every other byte
  of the file, line ends included, is unchanged, verified by reading the image's FAT on the host.
  - Without yes the TOS partition is byte-identical before and after (the existing sha256 check),
    `force` alone included.
  - When the two lines are not found the installer writes nothing and prints the line to type.
- Booting the installed image with an empty parameter line, through the toggled file, reaches
  the shell prompt.
- The zip, the floppy set and disk.img carry `LINUX.CFG` (disk.img's with the boot line active,
  its root being installed already); README steps 3 and 7 say "press Return", and the typed
  lines stay as the fallback.

## Out of scope

- A menu, a timeout, named entries, editing in the loader: `thoughts/20261227_loader_tui.md`.
- The ARGV protocol: the dialog is upstream of it.
- The loader writing the file, or an editor on the disk.
- What TOS, HDDRIVER or ICD make of a file Linux wrote on their partition: the Mega STE run.

## 2026-12-27: Activation

Promoted and activated in the same session on the maintainer's "promote and implement"; the
criteria above were written in that round and stand as the contract.

## 2026-12-27: Implementation notes

Commit `c457dd2`. `loader/linux.c`: an all-blank basepage line makes the loader read `LINUX.CFG`
from the current directory into a 1 KB buffer and join it into a 511-character argument line
(`#` to end of line dropped, CR, LF and tabs as spaces, runs collapsed), printed as
`LINUX.TTP: LINUX.CFG: ...`; with no file the usage text names the file. `Dgetpath` gives the
folder, which becomes `stlxdir=/FOLDER` (backslashes to slashes, `/` for the root) appended to
the kernel command line in the stub page after the typed or read line; a line that would not fit
in 255 characters with it is refused. The loader's text grew from 3.5 to 3.9 KB.

`userland/install.sh`: the source search collects `partition:folder` candidates, first the
loader's folder on every TOS partition, then (only if none) the root directory and the
first-level folders; one candidate is taken, several are listed and asked about (`force`
refuses). The toggle is pure hush, line by line with `read -r`, keeping each line's CR: a
non-comment line with an `initrd=` word gets `# `, a commented line with `root=/dev/` loses the
`#` and has that word replaced by the target; it requires exactly one of each and no `kernel=`
on the initrd line, else nothing is written. The TOS partition is remounted read-write for the
one write, then read-only again, and the file is compared with what was written (`cmp` added to
the installer's BusyBox). `install=...,cfg` answers the question yes; `force` alone leaves the
file as it is, so the unattended install still leaves the TOS partition byte-identical.

`tools/build-all.sh` writes `LINUX.CFG` in two shapes (release: install line active; disk.img:
boot line active) and the README's steps 3 and 7 say "press Return". `tools/dist.sh` and
`tools/floppy-test.sh` carry seven files. `tools/hatari-ttp-boot.sh` gained `-C` (empty
parameter line), `-F FILE` (a LINUX.CFG for the boot directory) and `-Q` (the kernel's console
is the screen: judge by the loader's jump line and the driver). `tools/install-test.sh` gained
the `folder` run. `docs/boot-handoff.md` documents the appended word.

## 2026-12-27: Close-out

Verification: `tools/build-all.sh` on the committed tree (green, dist included),
`tools/install-test.sh` with all eleven runs passed, `tools/floppy-test.sh` on the fresh dist
passed, plus three direct loader runs (file with comments and CR LF; typed line unchanged;
no file, usage) and a boot of the disk.img contents with an empty parameter line to the prompt.

Acceptance criteria:

- Empty line reads `LINUX.CFG`, joined, comments dropped, CR LF tolerated, the kernel prints the
  file's line: **verified**, the direct run (`Kernel command line: console=nfcon debug=nfcon
  stlxdir=/` from a file with a comment line, a trailing comment, a blank line and padded `--`)
  and the install test's `folder` boot.
  - No file either: **verified**, the usage run prints "no parameters and no LINUX.CFG in this
    folder" and names the file.
- A typed line is used unchanged, the file not read: **verified**, every other run of the install
  test and the boot tool types its line and none shows the `LINUX.CFG:` print.
- `stlxdir=<folder>` appended, Unix form, `/` for the root: **verified**, `stlxdir=/` on the
  GEMDOS drive and the release image, `stlxdir=/STLX` in the `folder` run.
- ROOT.TGZ from `stlxdir`, else root, else first-level folder, path printed; several listed and
  asked, refused under force: **verified** for the first path (`folder` run: "source: acsi0p1
  /STLX/ROOT.TGZ") and the root-directory fallback (every other install run has no `stlxdir`
  folder beyond `/`); the several-candidates branch is covered by reading only, no run makes two.
  - `tools/install-test.sh` with the files in `\STLX` and no ROOT.TGZ in the root: **verified**,
    the `folder` run.
- The LINUX.CFG swap on yes or `cfg`, every other byte unchanged, checked on the host:
  **verified**, `folder` run compares the file read with mtools against the expected result,
  with `root=/dev/acsi0p9` in the fixture rewritten to `acsi0p2`, and the other four files
  unchanged.
  - Without yes byte-identical, force included: **verified**, the `install` run's sha256 check.
  - Two lines not found, nothing written, the line printed: **verified** by reading the toggle's
    guard; no run exercises it.
- Booting the installed image with an empty line through the toggled file reaches the prompt:
  **verified**, the `folder` run's second boot (`-C -Q`, the marker shown on the screen).
- Zip, floppy set and disk.img carry `LINUX.CFG`, disk.img's with the boot line; README steps 3
  and 7 say "press Return", typed lines as fallback: **verified**, the zip lists seven files, the
  floppy test extracted and compared them, `mtype` on disk.img shows `# initrd=` and `root=`
  active, the README text as rewritten.

Out of scope: menu, timeout, entries, editing in the loader (not touched; the TUI thought keeps
them); ARGV (not touched); the loader writing the file or an editor shipped (neither); what TOS
makes of the file Linux wrote (noted for the Mega STE run in
`thoughts/20261204_real_partitioner_tables.md`). **Confirmed not drifted into.**

Intervention level: **none** (the maintainer answered the sparring questions and said "promote
and implement"; no correction during the implementation).

Spawn-outs: `thoughts/20261227_loader_tui.md` (the menu), the note in
`thoughts/20261204_real_partitioner_tables.md`, two entries in `project/lessons.md` (the
dialog's limit, BusyBox init's default table on no-MMU).
