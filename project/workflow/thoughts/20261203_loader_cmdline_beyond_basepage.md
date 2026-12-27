---
type: code
band: later
depends_on: [ttp_kernel_loader]
summary: |
  TOS hands a TTP at most 125 characters of arguments through the basepage. When a real command
  line (root=, console=, loader options) outgrows that, read it from a file next to the loader
  (LINUX.CFG) or honour the ARGV environment protocol instead of adding a second dialog.
---

# Loader command line beyond the 125-character basepage limit

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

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
