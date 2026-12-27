---
type: code
band: later
depends_on: [ttp_kernel_loader]
summary: |
  LINUX.TTP as a text-mode front end: boot entries (kernel, initrd, cpu/cache, command line) in a
  config file on the TOS side, a menu with a default taken on a timeout, the Mega STE 16 MHz and
  cache switches as entries rather than typed words, and the loader's own folder handed to the
  kernel. Replaces the desktop's parameter dialog, which on the Mega STE's TOS takes about 53
  characters.
---

# LINUX.TTP as a text-mode front end with a config file

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-27 |

## 2026-12-27: Initial thought

The maintainer's long-term picture of the loader, recorded as stated, after two findings from
reading the shipped README on the Mega STE:

1. The desktop's "Open Application" parameter field stops at about 53 characters on that TOS.
   The install line (53) fits exactly; the Mega STE variant with `cpu=16 cache=on` (69) and the
   boot line of README step 7 (79) cannot be typed at all. Every Hatari test bypassed the dialog
   by writing the basepage directly, so this never showed.
2. The installer could not find ROOT.TGZ in the folder LINUX.TTP was started from
   (`rejected/20261227_installer_source_search.md`).

The wish, in the maintainer's words: LINUX.TTP becomes a TUI which

- provides startup options, with defaults taken on a timeout, stored in a config file on the TOS
  side;
- passes the path of LINUX.TTP to Linux so that the installer can find ROOT.TGZ;
- addresses the Mega STE 16 MHz and cache options, so they are not typed either.

Shape as seen today, open to sparring: a `LINUX.CFG` next to `LINUX.TTP` with named entries
(install, boot, ...), each holding what the command line holds now (kernel, initrd, cpu, cache,
kernel command line); a menu on the ST screen listing the entries with the default marked and a
countdown; a key to edit the chosen entry's line before booting; the loader appends its own
folder to the kernel command line it builds. An empty basepage line opens the menu, a non-empty
one behaves as the loader does today, so every test and the README's lines keep working. The
installer, when it finishes, can write the boot entry with the right `root=` into the config,
which turns README step 7 into "pick Boot".

Relation to the other loader thoughts:

- `completed/20261227_loader_cmdline_beyond_basepage.md` proposed the config file for the
  125-character basepage limit, gated on evidence. The evidence came, from a stricter limit, the
  dialog's; the config file is this thought's mechanism, and the ARGV route does not help against
  a dialog.
- `rejected/20261227_installer_source_search.md` is the path-passing slice, small enough to go
  first.

Not sparred yet. Questions for the rounds: how much of the menu belongs in the loader's 128-byte
`args` world of `Cconws` and `Cconin` versus a GEM dialog; whether the loader should write the
config (the installer is on the Linux side and cannot write FAT safely while TOS is not running:
it could, the TOS partition is mounted read-only today by design); what the timeout does when a
monitor is not attached; whether the menu should offer a shell-free "install" that boots with
`initrd=INSTALL.CPI` without a line typed at all.

## References

- `completed/20261203_ttp_kernel_loader.md`: the loader as it is, argument parsing and the stub
  page command line.
- `completed/20261204_distribution_archive.md`: the README that exposed both findings.

## 2026-12-27: The config-file slice went ahead

`completed/20261227_loader_cmdline_beyond_basepage.md` (promoted today) takes the first two wishes
in their smallest form: a one-line `LINUX.CFG` read when nothing is typed, the loader's folder
handed to the kernel, and the installer flipping the file from the install line to the boot line
after it is done. What stays here: the menu, the timeout, named entries, and the Mega STE
switches as a choice rather than a `#` to remove. The sweep for that spar found the XBoot manual
in the vault (Nitz 1991, a boot manager with a menu, run from the AUTO folder): prior art for the
shape of this one.
