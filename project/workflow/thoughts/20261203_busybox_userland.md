---
type: code
band: mvp
depends_on: [fbcon_st_console]
summary: |
  BusyBox (hush, uClibc-ng, bFLT) as the shell on the fbcon and the ACSI root: the userland half
  of the initiative's "BusyBox shell on the fbcon" criterion, split from the console item. Adds
  the shell's resident size to the 4 MB working-set question.
---

# BusyBox userland: the shell on the console

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Seeded at the fbcon item's promotion

Split from `completed/20261203_fbcon_st_console.md` in sparring: the console milestone is provable
with a small init (text on a screenshot, injected keys echoed), and BusyBox is a build question
with its own failure domain (uClibc-ng, `tools/userbuild.sh` flags and the libgcc `-u` list,
elf2flt on a 500 KB+ binary, applet selection, per-process RAM of a flat binary). The initiative's
criterion "boots to a BusyBox shell on the ST hi-res framebuffer console" and the installer item's
"boots to the BusyBox shell on the root partition" are met by this item plus the console item.

Starting material: nugget-linux's `userland/busybox-nommu-base.config` (372 options on, hush as
the shell, `FEATURE_SH_NOFORK` and `FEATURE_SH_STANDALONE`, no ash) and its `build-userland.sh`,
which sets the bFLT stack to 10 KB with `flthdr -s` and prints "per-process RAM: data + bss +
stack" with a warning above 31 KB, because a flat binary's data segment must be one contiguous
block (under 32 KB it fits a single free page order). That number plus the text size is what the
initiative's open question on 4 MB still lacks after the console item reports the kernel side.

Open: hush or ash; which applets the "see Linux boot" goal needs (sh, ls, cat, mount, dmesg,
loadkeys for the German keyboard, free); whether `/sbin/init` is BusyBox init or stays a tiny
program that execs the shell; the German keymap via `loadkeys` (console item decision).
