---
type: code
priority: Must Have
band: mvp
depends_on: [fbcon_st_console, acsi_host_driver]
---

# BusyBox userland: the shell on the console

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |
| Backlog | 2026-12-03 |
| Active  | 2026-12-03 |
| Completed | 2026-12-04 |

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

## 2026-12-03: Socratic and adversarial rounds

Checked in the sources before the first question (`build/linux`, BusyBox 1.36.1 tarball in
`build/busybox-src/`, sha256 `b8cc24c9574d809e7279c3be349795c5d5ceb6fdf19ca709f80cde50e47de314`,
matching busybox.net's `.sha256`):

- **Shell.** BusyBox refuses ash as `sh` without an MMU (`shell/Config.src`: `SH_IS_ASH depends on
  !NOMMU`); hush is the only shell this kernel can run. Question (1) of the thought is settled by
  BusyBox, not by taste.
- **A flat binary's text is copied per process when it comes from ext2.** `fs/binfmt_flat.c`
  maps the text with `vm_mmap(file, MAP_PRIVATE)`; on no-MMU `mm/nommu.c` `do_mmap_private()`
  asks the filesystem for a direct mapping and, when it cannot (ext2 has no
  `mmap_capabilities`), allocates a power-of-two block (`alloc_pages_exact`, trimmed to the page
  count by `NOMMU_INITIAL_TRIM_EXCESS=1`) and `kernel_read()`s the file into it. Only ramfs
  (`fs/ramfs/file-nommu.c`: `NOMMU_MAP_DIRECT`) and romfs-on-MTD map in place, and
  `init/initramfs.c` truncates every file to its size before writing it so that the pages are
  contiguous: **programs in the initramfs are executed in place and shared; programs on the ACSI
  root are copied, once per running process, read off the disk at 380 KB/s the first time.**
  rootinit (78 KB) never showed this; a 400 KB BusyBox does.
- **Which applets avoid the copy.** hush with `FEATURE_SH_NOFORK` runs NOFORK applets in its own
  process: `free`, `echo`, `pwd`, `sync`, `fsync`. NOEXEC applets (`ls`, `uptime`, `df`, `ps`,
  `head`, `loadkmap`) are forked without exec on an MMU and vfork+exec'd on NOMMU, a text copy
  each; `cat`, `dmesg`, `mount` are plain applets, the same. `poweroff -f` calls `reboot(2)`
  directly, without `-f` it signals init.
- The toolchain's uClibc-ng has threads, the standard malloc (not `MALLOC_SIMPLE`), 4 KB stdio
  buffers, no wchar, no locale; nugget builds a thread-free uClibc for BusyBox ("~24 KB less per
  process"). `flthdr` is in the toolchain.
- The host has `loadkeys`, `dumpkeys` and `ckbcomp` (kbd 2.7.1, console-setup) but no
  `/usr/share/keymaps`; a German keymap for BusyBox's `loadkmap` can be generated here.

**Socratic**, three questions, maintainer's answers as decisions.

1. *Where BusyBox lives.* Offered: on the ext2 root (text copied per process, measured), in the
   initramfs (ramfs, text shared, the ACSI partition mounted as data, no pivot), or both built
   and decided by numbers. **Decision: both built, numbers decide.**
2. *Applet set.* Offered: the look-around set (hush without line editing, ls, cat, echo, pwd,
   mount, umount, df, free, uptime, dmesg, ps, sync, reboot, poweroff, halt; 200-300 KB
   estimated), the same plus grep, head, tail, more and vi (400-500 KB), or nugget's 372-option
   base. **Decision: look-around plus grep, head, tail, more, vi.** Line editing stays off: the
   VT's canonical mode handles backspace, and hush's editing is text and a per-process buffer.
3. *Init.* Offered: a respawning tiny init in C without stdio (open `/dev/tty0` as 0/1/2, setsid,
   marker line to `/dev/console`, vfork+exec `/bin/sh`, respawn, `reboot(2)` on SIGUSR2/SIGTERM),
   a one-shot exec init, or BusyBox init with an inittab. **Decision: BusyBox init with inittab**,
   revised by adversarial 1 below.

**Adversarial**, three challenges.

1. *Init cost.* BusyBox init on the ext2 root is a third text copy (PID 1 resident, hush, the
   child), 1.2-1.5 MB at the chosen applet set against 1.4 MB `MemAvailable`: it decides question
   1 by the back door, because the ext2 variant would be measured with a handicap the design does
   not have. **Conceded by the maintainer: init follows the root variant.** XIP root: BusyBox init
   with inittab (text shared, no cost). ext2 root: the respawning tiny init. The item records that
   the ext2 root cannot afford BusyBox init at this applet set.
2. *Root on ACSI.* If the XIP variant wins, the root filesystem is a ramfs from an initrd and the
   initiative's third criterion ("the root filesystem is a partition on an ACSI device ... survives
   a reboot") and the installer's "boots to the BusyBox shell on the root partition" are false as
   written; building it means deciding the rewording now. **Decision: ACSI holds the persistent
   system.** Programs come from an `INITRD.CPI` next to `VMLINUX.BIN` on the FAT partition (the
   loader passes `initrd=`, `tools/hatari-ttp-boot.sh -i` exists); the ACSI ext2 partition is
   mounted at boot and holds what persists (the marker file, user files, `/root` as the home
   directory; the inittab itself must be in the ramfs since init reads it before any mount);
   "survives a reboot" is tested on the partition. The initiative and the installer get a dated
   revision only when the numbers pick XIP.
3. *Decision rule, fixed before measuring.* Same applet set and the same command sequence on both
   roots (boot to the prompt, `ls -l /`, `cat /proc/meminfo`, `dmesg | head`, `free`, then `free`
   again): a variant is **disqualified** if any command fails to start (`ENOMEM` on exec) at
   16 MHz; among survivors the **larger `MemAvailable` after the sequence wins**; the time from
   the prompt to the output of `ls -l /` on the 8 MHz ST breaks a tie within 100 KB. **Accepted.**

**Settled without a question, recorded:**

- *German keymap: deferred to its own thought* (the console item accepted the US layout). Not
  only because `loadkmap` is one more NOEXEC applet: the German keysyms for ä ö ü ß are Latin-1
  bytes, the kernel has no `CONSOLE_TRANSLATIONS`, and the 8x16 font is in CP437 order, so an ä
  typed would draw as Σ. The German layout is a keymap plus a font-or-translation decision, with
  its own kernel-size cost, and nothing in "look around" needs it. The host can generate the
  binary keymap (`ckbcomp`, `loadkeys -m`), noted for the thought.
- *Build integration:* `tools/busybox-build.sh`, separate from `tools/userbuild.sh`: tarball into
  `build/busybox-src/` with the pinned sha256, BusyBox's `allnoconfig` plus a fragment kept in
  `userland/` (our own list, not nugget's 372-option base, so every applet is a deliberate line),
  built in the container with the uClinux toolchain, `flthdr -s` for the stack, text size and
  per-process RAM (data + bss + stack, warning above 31 KB as nugget does) printed. The two roots
  are staged by a script in `tools/` from a device-node list (the kernel build's `gen_init_cpio`
  for the cpio; `debugfs mknod` for ext2, which `tools/mkacsi-image.sh` already does for
  `/dev/console`): `/dev/console`, `/dev/tty0`, `/dev/null`, `/dev/zero`, `/dev/acsi0`,
  `/dev/acsi0p1`, `/dev/acsi0p2`.
- *`coninit`, `rootinit`, `init.S` stay.* Each is the regression check of a completed item
  (`tools/fbcon-test.sh`, `tools/acsi-root-test.sh`, the built-in initramfs boot); the shell
  check is a new script beside them. Four inits in a repo is a smell worth one line here, not a
  deletion of three oracles.
- *Verification shape:* `tools/shell-test.sh` (name free) with a driver generalised from
  `tools/fbcon-drive.py`: wait for the kernel's `Run /sbin/init` line or init's marker on the
  NatFeats log, type a command with the hold-and-release pattern, then poll screenshots
  (`hatari-shortcut screenshot`, decoded by `tools/screen-text.py`) until the expected output and
  the next prompt are on the screen, because the shell's output goes to the screen and leaves no
  trace on the log. Runs on the Mega STE at `cpu=16 cache=on` and on the stock ST at 8 MHz; the
  `free` numbers, the exec-failure count and the time to `ls` go into the item and close the
  initiative's RAM question.
- Kernel options are added only when BusyBox demonstrably needs them, each measured
  (`FEATURE_SH_STANDALONE` needs `/proc/self/exe`, present; hush's job control needs the VT's
  controlling-tty ioctls, present; nothing else is expected).

## References

- `completed/20261203_fbcon_st_console.md` ("Decisions", "Results", the footprint table, the four
  keyboard lessons), `completed/20261203_acsi_host_driver.md` ("Decisions", "Results"),
  `completed/20261203_first_boot_hatari_natfeats.md`, `completed/20261203_ttp_kernel_loader.md`
  (`initrd=` and the initrd's own pages), `backlog/20261203_atari_st_nommu_linux.md` ("Console
  works", "8 MHz / 4 MB decision accepted"), `backlog/20261203_tos_installer.md`.
- `thoughts/20261203_tick_and_wakeup_cost.md` and `thoughts/20261203_hz25_alternate_timer_c_ticks.md`
  hold the tick work; not folded in. `thoughts/20261203_block_read_path_cpu_cost.md` (34 cycles
  per byte: what every exec's text read costs).
- `project/lessons.md` § "Link 68000 user programs with libgcc's division helpers",
  § "A custom initramfs list needs /root", § "Hatari's control socket".
- nugget-linux `build/nugget-linux/userland/busybox-nommu-base.config`, `macplus.frag`,
  `build-userland.sh` (hush, `FEATURE_SH_NOFORK`, `FEATURE_SH_STANDALONE`,
  `BUSYBOX_EXEC_PATH="/proc/self/exe"`, `flthdr -s 10240`, the per-process RAM check, the
  thread-free uClibc, the `ls` patch that skips `lstat`).
- Kernel: `fs/binfmt_flat.c`, `mm/nommu.c` (`do_mmap_private`), `fs/ramfs/file-nommu.c`,
  `init/initramfs.c` (`vfs_truncate` before the copy), `mm/Kconfig` (`NOMMU_INITIAL_TRIM_EXCESS`).
- BusyBox 1.36.1: `shell/Config.src`, `include/applets.h` (NOFORK / NOEXEC), `init/halt.c`,
  `console-tools/loadkmap.c`.
- Vault: `<vault_root>/wiki/Nugget Linux.md` (one binary because contiguous memory is needed;
  1.2 MB free on the Mac Plus), `<vault_root>/wiki/Mackerel-68k.md` (minimal BusyBox shell on a
  68008). No vault note on uClinux flat binaries or XIP.

## 2026-12-03: Subagent stance review

Three fresh-context reviewers, each given only this file (plus read access to the kernel and
BusyBox sources for the first), at most 250 words, both priority-extreme bundles represented as
for the console item: domain canonicality and cost owner (the Should / Nice to Have bundle),
future-self (the Must Have bundle). Claims were checked against the sources before each response.

### Domain canonicality (Linux/m68k no-MMU, uClinux, BusyBox)

Critique: (1) the failure model is wrong: the no-MMU killer is contiguity, not copy time. The
text is one `vm_mmap`, so `do_mmap_private` needs one block of order `get_order(len)` (order 7,
512 KB, for a 400 KB BusyBox) **per exec**, trimmed only afterwards; after some churn `exec` fails
with `ENOMEM` while `MemAvailable` still shows a megabyte. Watch `/proc/buddyinfo`, not
`MemAvailable`; and nugget's "31 KB keeps it in a single page order" is the same fact for the
data block, every size is one power-of-two block. (2) In-place mapping is conditional and
unverified: it happens only when `FLAT_FLAG_RAM` is clear, which elf2flt sets whenever the text
has relocations; check `flthdr -p` for "Load-to-Ram". And only files unpacked by the initramfs
code are contiguous; a file `cp`'d into the ramfs silently falls back to a copy. (3) On NOMMU hush
re-executes itself through `/proc/self/exe` for every pipeline, subshell and NOEXEC applet, with
a fallback to `execve(argv[0])` only when `argv[0]` is absolute: `/proc` must be mounted before
`dmesg | head`, and the tiny init must mount it or exec the shell with `argv[0] = /bin/sh`. (4) A
10 KB stack is too small for hush and vi; a no-MMU stack overflow is silent corruption, size it
per binary (32-64 KB typical). (5) BusyBox's `loadkmap` wants `loadkeys -b` (bkeymap), not `-m`.
(6) BusyBox init treats `askfirst` as `respawn` on NOMMU; an external `INITRD.CPI` doubles its
footprint transiently until `free_initrd`.

Response: **accepted, all six; 1 is load-bearing.** (1) The decision rule gains the fragmentation
measure: `/proc/buddyinfo` after the command sequence (largest free order and its count) is
reported beside `MemAvailable`, and the disqualifier is any `exec` failure in the sequence, run
twice in a row. (2) Verified today: `rootinit` and `coninit` carry `Flags: 0x2 (Has-PIC-GOT)`
and no `Load-to-Ram`, so the flags we use produce mappable text; the build script fails the build
if `flthdr -p` shows `Load-to-Ram`. The XIP root is built only from the cpio, never by copying
into a ramfs. (3) `::sysinit:/bin/mount -t proc proc /proc` is the first inittab line, as nugget
has it; the tiny init mounts `/proc` before exec and passes `argv[0] = "/bin/sh"`. (4) The stack
is set from a measurement, not from nugget's 10 KB: hush runs the sequence and `vi` opens and
quits a file with a stack of 64 KB first, then the smallest power of two that leaves the
canary pattern intact at the stack's end is kept; recorded in the item. (5) `loadkeys -b`, noted
for the keymap thought. (6) Recorded; the initrd pages are freed, so the double footprint is
boot-time only, and boot-to-prompt is measured with it.

### Cost owner (RAM, 8 and 16 MHz CPU, disk, maintainer time)

Critique: (1) the ext2 variant is dead on arithmetic already in the file: 400-500 KB of text per
process, hush plus a child is two copies, a pipeline three, against 1440 KB `MemAvailable`, each
needing a contiguous power-of-two block; do the multiplication with the measured text size first
and build ext2 only if it passes on paper, which also kills the second init and halves the staging
script and the harness. (2) `MemAvailable` is the wrong metric on no-MMU (same as above). (3) CPU
time is first-order, not a 100 KB tie-break: on ext2 every `ls` is 450 KB at 380 KB/s plus 34
cycles per byte, about 3 s at 8 MHz, under a tick that already eats half the machine; on XIP the
initrd is read once from FAT and unpacked, a transient double footprint; report boot-to-prompt
with and without the initrd on both CPUs. (4) Per-process RAM is under-counted: data + bss +
stack ignores the heap (uClibc's 4 KB stdio buffers, hush's parse buffers); report the heap's
high-water mark after the sequence; and do not spend maintainer time on a thread-free uClibc
rebuild. (5) `vi`, `more`, `grep` add text to every copy; justify or drop; `vi` is the largest
applet chosen. (6) Four harness runs (two roots, two CPUs) with screenshot polling; let one
16 MHz run decide and run 8 MHz once.

Response: (1) **accepted as a gate, pending the maintainer's confirmation at promotion**, since
it changes a sparring decision: the build script prints the text size, and the ext2 root is
built and measured only if three copies of the text plus three data blocks fit in the `MemAvailable`
the console item measured (1440 KB) with 200 KB of headroom for the page cache of the file; if
the paper check fails, the ext2 variant is recorded as "fails on paper at N KB" and only the XIP
root is built. (2) accepted, above. (3) **accepted**: prompt-to-`ls` at 8 MHz is reported as a
first-order number next to the memory numbers, and boot-to-prompt is reported with and without
the initrd at both clocks; the decision rule stays memory-first because a variant that cannot
start a child has no speed to compare. (4) **accepted**: the heap high-water mark is taken from
`/proc/<pid>/status` (`VmData`/`VmSize` on nommu) or `/proc/<pid>/maps` after the sequence; the
uClibc rebuild is out of scope, the thread cost is reported as part of the measured number.
(5) **partially**: the maintainer chose the editing tools knowingly; the build prints the text
size with and without `vi`, so the cost is a number in the item, not a guess, and the item names
it. (6) accepted: the 16 MHz runs decide, the 8 MHz runs are one pass each.

### Future-self in six months

Critique: (1) decisions in two states: Socratic 3 says "BusyBox init with inittab", adversarial 1
reverses it; the first section's "Open:" list is never marked settled; Socratic 1 says "both
built", yet only the XIP layout is designed and the ext2 variant's layout is never described.
(2) Numbers without a source: 1.2-1.5 MB, 1.4 MB `MemAvailable`, 200-300 and 400-500 KB, 380 KB/s,
the 100 KB tie band; why disqualify at 16 MHz but tie-break at 8. (3) Unexplained terms: XIP,
bFLT, NatFeats, `coninit`/`rootinit`/`init.S`, hold-and-release, marker line, CP437, "the
initiative", "the installer item". (4) Promises pointing at nothing: the build script, the test
script, the staging script, the fragment, the keymap thought have no file names. (5) No owner or
decide-by for the two-variant measurement, the rewording, the keymap thought; the stage table
says Thought though sparring is complete; no priority in the frontmatter.

Response: **accepted, all five.** (1) The decisions as they stand after both rounds are the list
at the end of this section; the "Open:" list of the first section is superseded by it. The ext2
layout: BusyBox at `/bin/busybox` with its links on the ext2 partition, the tiny init at `/init`,
`/dev` nodes made by `debugfs`, `/etc/profile` only; the XIP layout: the same tree in an
`INITRD.CPI` built by `gen_init_cpio` from a list, `/etc/inittab` mounting `/proc` and the ext2
partition at `/root`, then `tty0::respawn:-/bin/sh`. (2) Sources: 1440 KB `MemAvailable` and
380 KB/s are the console item's footprint table (`completed/20261203_fbcon_st_console.md`,
"Results"); 34 cycles per byte is the ACSI item's; the text-size ranges are estimates from
nugget's build and are replaced by the build script's number; the 100 KB band is a judgement
call recorded as such; 16 MHz decides because the usability floor is the Mega STE
(`backlog/20261203_atari_st_nommu_linux.md`, "8 MHz / 4 MB decision accepted") and 8 MHz
breaks ties because it is where time hurts. (3) XIP: execute in place, the text mapped from the
ramfs pages instead of copied; bFLT: the uClinux flat binary format the kernel's `BINFMT_FLAT`
loads; NatFeats: Hatari's native-features channel the kernel's `nfcon` console prints to;
`coninit`, `rootinit` (`userland/`) and `init.S` (`initramfs/`) are the inits of the console, the
ACSI and the first-boot items; hold-and-release is `tools/fbcon-drive.py`'s keydown, 50 ms,
keyup; the marker line is a line init prints to `/dev/console` so the test knows the shell is
up; CP437 is the glyph order of the kernel's 8x16 font; the initiative is
`backlog/20261203_atari_st_nommu_linux.md`, the installer item `backlog/20261203_tos_installer.md`.
(4) Names: `tools/busybox-build.sh`, `userland/busybox.frag`, `tools/mkroot.sh` (staging both
roots), `tools/shell-test.sh` with `tools/shell-drive.py`, and
`thoughts/20261203_german_keymap.md`, seeded at promotion. (5) Owner is the maintainer, decide-by
is this item's close-out for the measurement and the rewording; the keymap thought has none (it
is `band: v1.0`); the stage table and priority are set at promotion, below.

**Decisions as they stand after the rounds and the review:**

1. Shell: hush, by BusyBox's NOMMU rule. Applets: ls, cat, echo, pwd, mount, umount, df, free,
   uptime, dmesg, ps, sync, reboot, poweroff, halt, grep, head, tail, more, vi; no line editing;
   `FEATURE_SH_NOFORK`, `FEATURE_SH_STANDALONE`, `BUSYBOX_EXEC_PATH=/proc/self/exe`.
2. Two roots, one applet set, one command sequence: XIP (BusyBox and BusyBox init with inittab in
   an `INITRD.CPI` on the FAT partition, the ACSI ext2 partition mounted at `/root`) and ext2
   (BusyBox and a respawning tiny init on the partition), the ext2 one only if it passes the paper
   check with the measured text size. Winner by the rule of adversarial 3 plus `/proc/buddyinfo`.
3. The ACSI partition holds what persists in both variants; the initiative and the installer are
   reworded by a dated section only if XIP wins.
4. German keymap: `thoughts/20261203_german_keymap.md` (`loadkeys -b`, CP437 versus Latin-1).
5. `coninit`, `rootinit`, `init.S` and their tests stay; the shell check is new.
6. Reported: bFLT text (with and without `vi`), data + bss + stack, the stack size chosen and
   how, heap high-water after the sequence, initrd bytes, `MemFree` / `MemAvailable` and
   `/proc/buddyinfo` after the sequence, exec failures over two sequences, boot-to-prompt with and
   without the initrd at 16 and 8 MHz, prompt-to-`ls` at 8 MHz.

End-of-round vault check: no hub page proposed; the synthesis (binfmt_flat's copy, ramfs's direct
mapping, the initramfs truncate) is kernel-internal and crosses no vault note.

## 2026-12-03: Promoted to backlog

Promoted as `type: code`, Must Have, `band: mvp` after the Socratic and adversarial rounds and the
three-stance review above; the maintainer accepted the cost owner's gate on the ext2 variant
(built only if three copies of the measured text plus three data blocks plus 200 KB of headroom
fit in the console item's 1440 KB `MemAvailable`) and confirmed the criteria and exclusions
below as written. Re-sweep with implementation tokens (buddyinfo, binfmt_flat, initrd,
gen_init_cpio, debugfs, inittab, `/proc/self/exe`) found only the loader item's initrd handling
(`completed/20261203_ttp_kernel_loader.md`: `initrd=`, the initrd gets its own pages, the ST
`free_initrd_mem` frees them all), already cited.

Done at this promotion: `thoughts/20261203_german_keymap.md` seeded (`loadkeys -b` for a bkeymap
on the host, CP437 font versus Latin-1 keysyms, `CONSOLE_TRANSLATIONS` cost), `band: v1.0`.

Work plan, in order, after activation: (1) a dated "Decisions" section with shell, applets, init
shape, keymap and the reasons (mostly written above, to be restated with the measured numbers);
(2) `tools/busybox-build.sh` and `userland/busybox.frag`: checksummed tarball into
`build/busybox-src/`, `allnoconfig` plus the fragment, container build with the uClinux toolchain,
`flthdr -s` from the stack measurement, fail on `Load-to-Ram`, print text (with and without `vi`),
data + bss + stack, and the ext2 paper check; (3) `tools/mkroot.sh` staging the XIP root
(`INITRD.CPI` from a `gen_init_cpio` list: BusyBox, links, inittab mounting `/proc` and
`/dev/acsi0p2` on `/root`, `tty0::respawn:-/bin/sh`, device nodes) and, if the gate passes, the
ext2 root (BusyBox, links, the tiny init `userland/stlxinit.c`, device nodes through
`tools/mkacsi-image.sh`); (4) the prompt on a headless screenshot from the ACSI image,
`tools/shell-drive.py` typing the command sequence and polling screenshots, at 16 MHz and on the
8 MHz ST, the reboot-persistence check on the partition; (5) the footprint, fragmentation and
time numbers into this item and a dated section in the initiative closing its RAM question, the
root decision by the written rule, and the initiative / installer rewording only if XIP wins;
(6) `tools/shell-test.sh` wiring the checks with distinct exit codes. Commit as you go; export the
kernel patches with each kernel change (none is expected).

## 2026-12-03: Promoted to active

Acceptance criteria and out-of-scope list reaffirmed unchanged by the maintainer at activation
(two questions, both answered "accurate"). Starting point: the console kernel of patch 0006
(`vmlinux.bin` 1302 KB, `MemAvailable` 1440 KB with the ACSI root mounted and `rootinit`
running, `atarist_defconfig` as listed in the initiative), booted through `LINUX.TTP` by
`tools/hatari-ttp-boot.sh`, which already takes `-I image -i cpio` and expects `INITRD.CPI` in the
image; the BusyBox 1.36.1 tarball is in `build/busybox-src/` with its checksum verified; the
kernel build left `usr/gen_init_cpio` for the device nodes of the cpio; the toolchain's `flthdr`
is proven on `rootinit` (no `Load-to-Ram`). Work follows the plan in the promotion section: the
decisions restated with numbers, the build script and fragment with the ext2 paper gate, the
root staging, the shell on a screenshot at 16 and 8 MHz, the footprint and timing numbers into
this item and the initiative, and `tools/shell-test.sh`.

## 2026-12-04: Criteria revision

The rule of adversarial 3 produced a verdict (the initramfs root, by 44 KB of `MemAvailable` and
0.46 s of `ls` at 8 MHz) that the maintainer judged noise against what the rule had not weighed:
5-10 s of boot for the initramfs, and the initiative's "root on an ACSI partition". Decision at
close-out: **both shapes stay first-class and the installer item picks**, since what the installer
writes to the disk is where the choice has consequences. `tools/mkroot.sh -x` and `-e` both stay,
`tools/shell-test.sh` tests both, and `backlog/20261203_tos_installer.md` gains the dependency on
this item and the question.

**Criterion 4 updated to:** "... the written rule's verdict is recorded, and the choice between
the two shapes is deferred to the installer item, both staying buildable and tested; ..."

**Out of scope updated:** the rewording of the initiative's third criterion and the installer's
second is the installer item's, when it decides.

## Acceptance criteria

- `tools/busybox-build.sh` builds BusyBox 1.36.1 (hush; the applet set of decision 1) from a
  tarball whose sha256 it verifies, with the uClinux toolchain in the container, into a bFLT
  whose `flthdr -p` shows no `Load-to-Ram`; it prints the text size with and without `vi`,
  data + bss + stack and the stack size chosen, and fails on a checksum or flag mismatch.
- In headless Hatari (Mega STE, `cpu=16 cache=on`, 4 MB, mono; `console=tty0 console=nfcon`)
  booted through `LINUX.TTP` from an ACSI image made by the repo's tools, a hush prompt appears
  on the screen, a command typed through the control socket (`ls -l /`, then `free`) has its
  output on a screenshot verified by `tools/screen-text.py`'s glyph matching, and the same passes
  on the stock ST (`-m st -c 8`); a file written on the ACSI ext2 partition from the shell is
  present after a reboot of the emulator.
- The command sequence `ls -l /`, `cat /proc/meminfo`, `dmesg | head`, `free`, `free` runs twice
  in a row on the winning root without an exec failure (no `can't re-execute`, no `ENOMEM`, no
  `Cannot allocate memory` on the screen or the log).
- This item records, for each variant built (XIP; ext2 if it passed the paper gate, else the gate's
  arithmetic): bFLT text, data + bss + stack, the stack size and how it was chosen, heap
  high-water after the sequence, initrd bytes, `MemFree` / `MemAvailable` and `/proc/buddyinfo`
  after the sequence, boot-to-prompt at 16 and 8 MHz with and without the initrd, and
  prompt-to-`ls` at 8 MHz; the written rule's verdict (exec failure disqualifies, larger
  `MemAvailable` wins, 8 MHz `ls` time breaks a tie within 100 KB) is recorded, and the choice
  between the two shapes is deferred to `backlog/20261203_tos_installer.md`, both staying
  buildable (`tools/mkroot.sh -x` / `-e`) and tested; the initiative's RAM question gets a
  dated section with the numbers.
- `tools/shell-test.sh` runs the two checks above with distinct exit codes, failing on a blank or
  TOS-only screen, a missing prompt, missing command output, an exec failure or a lost marker file.

## Out of scope

- German keymap: `thoughts/20261203_german_keymap.md`. Line editing and history in hush.
- The tick and wakeup cost: `thoughts/20261203_tick_and_wakeup_cost.md`,
  `thoughts/20261203_hz25_alternate_timer_c_ticks.md`.
- Networking, a thread-free uClibc rebuild, nugget's `ls` patch, any applet beyond decision 1.
- Changing or removing `coninit`, `rootinit`, `init.S` or their tests.
- Rewording the initiative's third criterion and the installer's second: the installer item
  decides the root shape and rewords then.
- The real Mega STE run: the initiative's acceptance run
  (`backlog/20261203_atari_st_nommu_linux.md`, open questions).

## 2026-12-03: Decisions: hush with 26 applets, two root shapes, an init per shape, 16 KB of stack

Measured before deciding, with `tools/busybox-build.sh -c` (22 s a build in the container):

| BusyBox 1.36.1 build | bFLT | text (ELF) | data + bss | applets |
| --- | --- | --- | --- | --- |
| `userland/busybox.frag` | 259,824 bytes | 233,256 | 25,940 + 19,248 = 46,416 | 26 |
| the same without `vi` | 241,292 | 215,336 | 45,136 | 25 |

So **`vi` costs 17,920 bytes of text**, and the whole shell is 233 KB of text against nugget's
few hundred KB for 372 options. Of the 46 KB of data + bss, 32 KB are uClibc-ng's: the
linuxthreads tables `__pthread_handles` (16 KB) and `pthread_keys` (8 KB) and the fixed stdio
buffers `_fixed_buffers` (8 KB); `coninit` carries the same 37 KB baseline. A thread-free
uClibc, nugget's cure, is out of scope and this is the measured price of not building one.

**Shell: hush**, by BusyBox's own rule (`SH_IS_ASH depends on !NOMMU`). **Applets** (the
fragment is the list): the look-around set ls, cat, echo, pwd, uname, mount, umount, df, free,
uptime, dmesg, ps, sync, reboot, poweroff, halt, plus grep, egrep, fgrep, head, tail, more, vi,
plus init for the initramfs shape; `FEATURE_SH_NOFORK` (free, echo, pwd, sync run inside hush),
`FEATURE_SH_STANDALONE` with `/proc/self/exe`, no line editing (the VT's canonical mode handles
backspace; hush ignores `PS1` without fancy prompts anyway and prints `/ # `). The build applies
the fragment over `allnoconfig`, so every option is a deliberate line: BusyBox's old kconfig
resets a `KCONFIG_ALLCONFIG` fragment in its second `allnoconfig` pass (8 of 80 lines survived
the first attempt), so `tools/splice-config.py` splices it into `.config` before `oldconfig` and
the script checks that every line is in the result.

**Two root shapes, one applet set** (`tools/mkroot.sh`), as the sparring decided, both built
because the ext2 paper check passed (3 x 233 KB + 3 x 64 KB + 200 KB = 1075 KB against 1440 KB):

- *XIP*: `INITRD.CPI` (266,752 bytes, 46 entries, written by the kernel build's `gen_init_cpio`
  from a list) with BusyBox, its 25 links, BusyBox init and an inittab (`mount /proc`,
  `dmesg -n 4`, `mount -t ext2 /dev/acsi0p2 /root`, the uptime to `/dev/console`,
  `tty0::respawn:-/bin/sh`, `sync` and `umount /root` at shutdown), the device nodes and
  `/etc/profile`. The loader passes `initrd=INITRD.CPI` from the FAT partition; the kernel
  maps the text in place and every process shares it (`/proc/<pid>/maps` shows `/bin/busybox`
  on device 00:03, the ramfs). The ACSI partition holds what persists, mounted on `/root`.
- *ext2*: BusyBox and its links on the partition, `/init` = `userland/stlxinit.c`, a 57 KB bFLT
  (37 KB of it uClibc's data block) that mounts `/proc`, sets the console log level, reports
  the uptime on `/dev/console`, starts `-sh` on `/dev/tty0` in its own session and again when
  it exits, and handles `poweroff`/`reboot`/`halt`'s signals with `reboot(2)`; the kernel
  copies BusyBox's text per process (`maps` shows `/bin/busybox` on 1c:02, the partition).
  Device nodes are made by `tools/mkacsi-image.sh -n` through debugfs, which turned out to
  take a *name*, not a path: the console item's `mknod dev/console` had created a root entry
  called `dev/console`, unnoticed because the kernel opens the initramfs's console before
  pivoting; the copied entries are also handed to root (`mke2fs -d` keeps the host uid).

**Init follows the shape** (adversarial 1): BusyBox init on the initramfs root, where its text
is shared; `stlxinit` on ext2, where BusyBox init would be a third 233 KB copy.

**Both inits set the console log level to 4.** The first driven sessions hung: `random: crng
init done`, fed by the first keystrokes, was drawn on the screen while a key arrived, the
console item's known 1.3 ms limit lost the byte, the driver released all keys, and the `"` typed
with Shift arrived as `'`; hush waited for the closing quote. nugget's inittab has `dmesg -n 4`
for this. Kernel errors (`KERN_ERR` and up, panics) still reach the screen.

**Stack: 16 KB** (`flthdr -s`). The whole test sequence plus `vi /etc/profile` and `:q` ran on
8 KB; nugget ships 10 KB on the same hush; a no-MMU overflow is silent corruption, so twice the
bracket. 16 KB also keeps data + bss + stack at 62,800 bytes, one 64 KB block per process
(order 4); 32 KB had made it 128 KB. The "31 KB" rule from nugget's script is that same fact
for their smaller data: every process is one power-of-two block.

**Keymap: US now**, `thoughts/20261203_german_keymap.md` later (seeded at promotion).

**Verification** (`tools/shell-test.sh`, `tools/shell-drive.py`): the driver types every key as
an ST scancode with Shift held for the US shifted characters (Hatari reads a one-character event
as a character through the host layout and a longer one as a number with base 0, so the eight
single-digit scancodes go as `0x02`..`0x09`), waits for the shell's output on screenshots it
polls (the shell writes to the screen only), and keeps one PNG per command; it waits for the PNG
file, not for Hatari's "screen dump saved" line, which is block-buffered into the log. Each
command ends in `echo ok-"N"` so the output `ok-N` differs from the echoed command line.

## 2026-12-04: Results

Verified with `tools/shell-test.sh` (both variants, all three runs, exit 0; `build/shell-test/`)
on repo commit `9cad8ce`, kernel patch 0006 unchanged (no kernel change was needed: BusyBox
needed nothing beyond `PROC_FS`, which was there). Every run typed on the ST keyboard through the
control socket and read the shell's output off screenshots of the ST screen.

| Run | XIP root (BusyBox in `INITRD.CPI`, partition on `/root`) | ext2 root (BusyBox on the partition, `stlxinit`) |
| --- | --- | --- |
| A. Mega STE 16 MHz, prompt, sequence (`ls -l /`, `cat /proc/meminfo`, `dmesg \| head`, `free`, `free`) twice, buddyinfo, status, maps, marker, timings, `vi` | passed, no exec failure | passed, no exec failure |
| B. the same image again: `cat /root/marker` | `stlx marker written by the shell` | the same |
| C. stock ST 8 MHz: prompt, timings, `free` | passed | passed |

**Footprint and time**, from the `free`, `/proc/buddyinfo`, `/proc/<pid>/status` and
`/proc/uptime` output on the screenshots and the init's line in the log (16 MHz unless said):

| Measure | XIP root | ext2 root |
| --- | --- | --- |
| BusyBox bFLT: text / data + bss / stack | 233,256 / 46,416 / 16,384 bytes, one 64 KB block per process | the same binary |
| `INITRD.CPI` | 266,752 bytes (text, links, inittab, nodes) | none |
| `MemFree` / `MemAvailable` with the shell idle after two sequences | 1424 / **1140 KB** | 1212 / **1096 KB** |
| `used` (`free`) | 900 KB | 1120 KB |
| largest free block (`/proc/buddyinfo`, orders 0..10) | 1 MB (`1 0 0 2 0 0 1 0 1 0 0`) | 1 MB (`0 0 1 1 1 0 0 0 1 0 0`) |
| hush: `Mem:` (data block and heap) / `Shared:` (text) | 85,620 / 233,516 bytes | 85,620 / 233,516 bytes |
| init: `Mem:` / `Shared:` | BusyBox init 89,716 / 233,516 | `stlxinit` 48,408 / 41,004 |
| exec failures over two sequences (`ENOMEM`, `can't`, `re-execute`, loader errors) | 0 | 0 |
| boot to init, 16 MHz / 8 MHz ST | 13.2 s / 23.5 s | 8.1 s / 13.7 s |
| one exec (`cat`, nothing drawn), 16 / 8 MHz | 1.24 / 2.70 s | 1.21 / 2.57 s |
| prompt to the output of `ls -l /` plus one exec, 16 / 8 MHz | 5.40 / **12.28 s** | 5.74 / **12.74 s** |
| `free` at 8 MHz, `MemAvailable` | 1148 KB | 1100 KB |

`Mem:` is the same on both roots because no-MMU `/proc/<pid>/status` puts file-backed text
under `Shared:` whether it was copied or mapped; `free`'s `used` shows the copies: 220 KB more on
ext2 (hush's text, `stlxinit`'s text and block, minus BusyBox init's block). The initrd's 260 KB
of ramfs pages are not `MemAvailable` on the XIP root (unevictable), which is why the two
`MemAvailable` numbers are close although `MemFree` differs by 212 KB.

**The root decision by the rule of adversarial 3**: no variant disqualified (no exec failure in
two sequences at 16 MHz on either); `MemAvailable` XIP 1140 KB against ext2 1096 KB, a 44 KB
difference inside the 100 KB tie band; the tie-breaker, prompt-to-`ls` on the 8 MHz ST, 12.28 s
against 12.74 s. **By the rule, the XIP root wins**, by 44 KB and 0.46 s (3.7 %). What the rule
did not weigh: the initramfs costs 5.1 s of boot at 16 MHz and 9.8 s at 8 MHz (unpacking 260 KB
plus the loader's copy), and it moves the root off the ACSI partition, which the initiative's
third criterion and the installer's second name. The maintainer decides at close-out whether the
rule stands or the margin is noise and the ext2 root is the design; the rewording of the
initiative and the installer waits for that.

**Where the time goes**, bracketed with `/proc/stat` (USER_HZ ticks) around single commands on
the XIP root at 16 MHz, then profiled with Hatari (`profile on` at `ksys_sync`, `profile cycles`
at `sys_chdir`, aggregated per `System.map` symbol; scripts in `build/shell-test/xip/prof/`):

| Command | Added over the bare bracket | User time |
| --- | --- | --- |
| one exec, nothing drawn (`cat /proc/uptime > /dev/null`) | 0.74 s | 0.10 s |
| five `echo a > /dev/null` (builtins, no fork) | 0.34 s | |
| one 78-character line drawn | 0.50 s | |
| `ls -l / > /dev/null` | 1.64 s | 0.56 s |
| `ls -l /` drawn (eleven lines) | 5.48 s | |

Eight 78-character `echo` lines drawn: **2.74 s, 43.8M cycles, 0.34 s a line**: `memmove` +
`mono_copyarea` + `bit_bmove` 8.8M (20 %: fbcon's `SCROLL_MOVE` is `fbcon_redraw_blit`, a cell
compare that hands the driver one `bmove` per run of equal cells, 16 scan lines high, so a
scroll is 1048 small `memmove`s and the driver's one-move path is never reached),
`fbcon_redraw_blit` + `bit_putcs` + imageblit 4M (9 %), user space 6.7M (15 %, hush's parser:
0.8M cycles a line), `do_con_write` and the tty layer 2.3M (5 %, 2000 cycles a character), the
tick about 11M (25 %), the rest spread. The console item's "+0.88 s for the boot log" measured a
replay (the VT fills its cell buffer at `con_init`, fbcon draws it once at takeover), not live
drawing. Both costs are their own thoughts: `thoughts/20261203_console_output_cost.md` (the
profile and three levers) and `thoughts/20261203_exec_and_shell_command_cost.md` (0.74 s an exec
on both roots, so not the text copy; 140 relocations, so not relocation).

**Found on the way, now recorded:**

1. *A kernel message drawn while a key arrives loses the key* (console item's 1.3 ms limit), and
   `random: crng init done` is fed by the first keystrokes: both inits set the console log level
   to 4. Lesson: `project/lessons.md` § "A printk drawn on the screen console while a key arrives".
2. *debugfs's `mknod` takes a name, not a path*: the ACSI item's `mknod dev/console` had made a
   root entry called `dev/console`. Lesson: `project/lessons.md` § "debugfs's mknod takes a name".
3. *Hatari's stdout is block-buffered into the log*, and a one-character key event is a character:
   `project/lessons.md` § "Hatari's stdout is block-buffered".
4. *BusyBox's kconfig resets a `KCONFIG_ALLCONFIG` fragment*: `project/lessons.md`
   § "BusyBox's kconfig ignores most of a KCONFIG_ALLCONFIG fragment".
5. *The text copy and the in-place mapping, and `Shared:` in status*: `project/lessons.md`
   § "On no-MMU, a flat binary's text is copied per process".
6. *Console drawing must be measured live*: `project/lessons.md` § "Measure console drawing on lines fbcon draws live".
7. hush without `FEATURE_EDITING` prints `cwd # ` and ignores `PS1`; `/etc/profile` is read
   (`HOME` is `/root`). BusyBox init's `starting pid` lines go to the new tty, so one appears on
   the screen above the banner.

**Spawn-outs** (written with these results):

- `project/lessons.md`: the six lessons above.
- `thoughts/20261203_console_output_cost.md`, `thoughts/20261203_exec_and_shell_command_cost.md`,
  `thoughts/20261203_german_keymap.md` (at promotion).
- The initiative (`backlog/20261203_atari_st_nommu_linux.md`): the shell's resident size and the
  two drawing and exec numbers in a dated section, closing the RAM side of its open question.
  Operational knowledge is in `README.md` ("The shell"), `docker/README.md` and the script
  headers; no `project/reference/` doc.

Commits: `286d2df` build, roots, image nodes; `da0ca1f` the shell test and the inits' log level;
`9cad8ce` README, lessons, thoughts, decisions, 16 KB stack.

## 2026-12-04: Close-out

Acceptance criteria walked against the full run of `tools/shell-test.sh` on repo commit `9cad8ce`
(both roots, runs A, B and C, exit 0; `build/shell-test/final.out`, per-variant `results.txt`),
with no code change since; the older checks (`tools/acsi-root-test.sh -o "cpu=16 cache=on"`,
`tools/fbcon-test.sh -q`, `tools/hatari-ttp-boot.sh`, `tools/hatari-boot.sh`) re-run after the
image tool change, all exit 0.

1. `tools/busybox-build.sh` from the checksummed tarball, no `Load-to-Ram`, sizes with and
   without `vi`, data + bss + stack and the stack chosen, failing on a mismatch: **verified**
   (`-c`: text 233,256 / 215,336, `Flags: 0x2 (Has-PIC-GOT)`, stack 16,384; the checksum and
   flag checks are the script's first and last `exit 1`).
2. hush prompt and the output of `ls -l /` and `free`, typed through the control socket, on
   screenshots at 16 MHz and on the 8 MHz ST from an ACSI image; the marker present after the
   reboot: **verified**, on both roots (runs A, B, C).
3. The sequence twice without an exec failure on the winning root: **verified**, zero failures on
   both roots.
4. The numbers per variant, the rule's verdict recorded, the choice deferred to the installer
   item with both shapes buildable and tested, the initiative's dated section: **verified under
   the criteria revision of 2026-12-04** ("Results", the initiative's "BusyBox shell on the
   console" section, `backlog/20261203_tos_installer.md`'s "The root shape is decided here").
5. `tools/shell-test.sh` with distinct exit codes: **verified**, codes 1-6 in its header, 0 on the run.

Out of scope, confirmed not drifted into: the German keymap (`thoughts/20261203_german_keymap.md`),
hush line editing (off), the tick and wakeup work (both thoughts untouched), networking, a
thread-free uClibc (its 32 KB per process reported, not fixed), nugget's `ls` patch, applets
beyond decision 1 (26), `coninit`, `rootinit`, `init.S` and their tests (unchanged, passing),
the initiative's and the installer's wording (the installer item's, when it decides), the real
Mega STE run (the initiative's acceptance run).

**Intervention level: none.** The maintainer answered the sparring, promotion, activation and
root-shape questions and approved the close-out; the detours (debugfs's name-not-path `mknod`,
Hatari's buffered stdout and one-character key events, the entropy printk that ate a Shift,
BusyBox's kconfig resetting the fragment, the cost of drawing a line) were found and fixed from
the logs, the screenshots and the profiler. Recorded in `project/instrumentation/closeouts.csv`.

Spawn-outs are listed in the "Results" section and were written before this move.
