---
type: code
band: mvp
depends_on: [tos_installer]
summary: |
  The installer finds ROOT.TGZ only in the root directory of a TOS partition, while the README
  told the user to put everything in one folder. Let the loader name its own folder on the kernel
  command line so the installer looks there first, and fall back to the root and the first-level
  folders of every TOS partition when nothing names a folder.
---

# Installer: find ROOT.TGZ in the folder LINUX.TTP was started from

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-27 |
| Rejected | 2026-12-27 |

## 2026-12-27: Initial thought

Raised by the maintainer while reading the shipped README against the installer's source. The
question was "does ROOT.TGZ need to be in the root of the partition?" and the answer today is yes:
`userland/install.sh` mounts each FAT partition read-only and tests `$TOS/ROOT.TGZ` at the top
level, nothing else. README step 2 said "into one folder", so a user following it got "no TOS
partition with ROOT.TGZ found" after the kernel and the installer had already booted. The README
was corrected the same day (commit 85511ae: ROOT.TGZ into the root directory, the other three
files anywhere); this item removes the restriction instead of documenting it.

The maintainer's framing: the loader should pass its own path to Linux so the installer can find
ROOT.TGZ. That is the first of three loader wishes recorded in
`thoughts/20261227_loader_tui.md`; it is small enough to ship on its own, ahead of the TUI.

### Sparring record (self-run, the maintainer's statements as given)

Socratic:

- *Why does the installer not know where it came from?* Because nothing tells it. TOS starts a
  TTP with the program's folder as the current directory, and `loader/linux.c` opens
  `kernel=VMLINUX.BIN` relative to it, but the loader never puts that path anywhere the kernel
  sees. Drive letters are a TOS concept: the kernel sees `/dev/acsi0pN`, not `C:`.
- *How would the path travel?* The loader builds the kernel command line itself in the stub page
  (`CMDLINE_MAX` 256 bytes), after the 126-byte basepage limit has been applied to what the user
  typed. Appending one word there, say `stlxdir=C:\STLX`, costs the user no characters in the
  desktop dialog. The kernel hands init every `key=value` word it does not consume as an
  environment variable, which is how `install=` already reaches the script.
- *How does the installer map `C:\STLX` to a partition?* It does not need to: it strips the drive
  letter and tests `<dir>/ROOT.TGZ` on every TOS partition in turn, the same loop as today with a
  second path. The partition that also carries the loader's folder is overwhelmingly the one.
- *What when nothing names a folder?* An older loader, a shell that does not set the default
  directory, or a hand-typed `install=` test run. Then the search widens: the root directory,
  then each first-level folder, of every TOS partition, in table order.
- *More than one ROOT.TGZ?* Two installs' worth of files on one disk is plausible (an old copy in
  `OLD\`). Print every candidate with its partition, path and size and ask which; under `force`
  refuse, because an unattended run must not guess.

Adversarial:

- *The README now says where ROOT.TGZ goes. Why spend an item on a convenience?* Because the
  failure is late and the fix is a reboot into TOS and a file move, after a user has already done
  everything else right; and because every other file may sit in the folder, so the exception is
  the kind that gets forgotten. The change is one loader word and some twenty lines of shell.
- *Searching folders can pick the wrong archive silently.* Only if it picks silently. The
  installer already prints its source line; it will print the folder too, and ambiguity asks.
- *`mount -t msdos` names: is the lookup case-insensitive?* The msdos filesystem matches short
  names regardless of case, which is why `$TOS/ROOT.TGZ` works today; a path from the loader
  arrives in whatever case TOS gives, and the same holds. Needs one test with a lower-case folder
  name in the image.
- *Why not let the TUI do all of this later?* The TUI needs the same loader word and the same
  installer search; shipping them first makes the TUI thought smaller and unblocks the next Mega
  STE run, where a folder is what a person naturally makes.

### Proposed acceptance criteria (for the promotion questions)

- Started from a folder, LINUX.TTP names that folder on the kernel command line and the
  installer takes ROOT.TGZ from it: `tools/install-test.sh` passes with the four files in a
  subfolder of the TOS partition and ROOT.TGZ absent from the root directory.
- Without a named folder the installer finds ROOT.TGZ in the root directory or a first-level
  folder of any TOS partition and prints the partition and path it took.
- With more than one candidate it lists them and asks; under `install=...,force` it refuses with
  a message naming them.
- The loader's extra word adds nothing to what the user types: the install line in the README
  stays as it is.
- README step 2 no longer requires the root directory.

## References

- `completed/20261204_tos_installer.md`: the installer's design and its source loop.
- `completed/20261203_ttp_kernel_loader.md`: how the loader builds the command line it hands over.
- `thoughts/20261227_loader_tui.md`: the loader vision this is the first slice of.
- `thoughts/20261203_loader_cmdline_beyond_basepage.md`: the desktop's parameter field, which
  this item must not consume.

## 2026-12-27: Rejected

Not declined: folded. In the sparring of the loader config file the maintainer said "loader's
folder ... same for ROOT.TGZ", and the path-passing word, the installer's search order and the
test with the files in a subfolder became criteria of `active/20261203_loader_cmdline_beyond_basepage.md`.
This file keeps the sparring record of the search itself (candidates, ambiguity, case) for that
item to implement against. Nothing here was rejected on its merits.
