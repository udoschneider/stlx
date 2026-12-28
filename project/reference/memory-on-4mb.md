# Memory on a 4 MB machine without an MMU

Where the memory goes, why a program can fail with hundreds of KB free, how to measure a change and
which levers have worked. The numbers come from `completed/20261227_slip_networking.md` and are from
Hatari as a 4 MB Mega STE.

## The rule that matters most

Without an MMU, memory can't be pieced together from scattered pages. **A program starts only if one
contiguous block holds its data, bss and stack.** It is a power-of-two block, or since patch 0022 any row
of free pages that is long enough. From an ext2 root the first process
that runs a program also loads its text into one block; every later process shares that copy for as
long as one of them keeps it mapped.

| Program | data + bss + stack | Block | Text loaded from ext2, once |
| --- | --- | --- | --- |
| BusyBox (shell and all applets) | 31,504 bytes | **32 KB** (order 3) | 269 KB |
| Installer's BusyBox | 29,904 bytes | 32 KB (order 3) | in place, from the initramfs |

BusyBox sits only **1,264 bytes** under the 32 KB limit. One byte over and every process needs a 64 KB
block, which is what broke the installer (below). `tools/busybox-build.sh` prints this sum and keeps
it in `build/busybox/report.txt`: read it after every change to `userland/busybox.frag`.

A pipeline such as `dmesg | head` in a shell means three BusyBox processes at once: three 32 KB
blocks, one text.

**The text needs the longest row of free pages**: 268 KB. Since patch 0022 any row that is long enough
will do; before, it had to be an aligned block, 512 KB for BusyBox. A machine in use may have neither, so
`userland/stlxinit.c` keeps BusyBox's text mapped from the start. Before it did, `exit` in the only shell freed the text, and no shell could start again. The other side
of this: `exec PROGRAM` in the shell doesn't free the text either (308 KB available to the program
instead of 608 KB, Hatari, 2026-12-28).

## Two kernels

Both are in every release and start the same installed system. `tools/release-test.sh` measures them with
`free` at the prompt, at 8 MHz, right after the boot (2026-12-28):

| | `LINUX.TTP`, no networking | `NETLINUX.TTP` |
| --- | --- | --- |
| Kernel | 1,430,628 bytes | 2,115,780 bytes |
| Available at the prompt | **1172 KB** | 412 KB |
| Free block of 1 MB | yes | no |

**The floor for the small one is 1,100 KB and one free 1 MB block**; the test fails with exit status 4
below it. A program that needs more than the networking kernel has belongs on `LINUX.TTP`.

## The budget

These are for the kernel with networking.

| State (rootinit's report) | `MemAvailable` |
| --- | --- |
| before the networking item, no network stack | 1336 KB |
| the same with smaller reserves (patch 0010) | 1568 KB |
| network stack added, untrimmed, without patch 0010 | 328 KB |
| the same with its configuration trimmed | 580 KB |
| trimmed, with patch 0010 | 804 KB |
| the release, `sl0` up, before the C library change | 704 KB |
| **the release, `sl0` up** | **792 KB** |

**The floor is 700 KB with `sl0` up.** `tools/slip-test.sh` fails with exit status 4 below it. That
leaves 92 KB for whatever comes next, so measure before adding to the kernel.

## Measuring a change

1. **Kernel size:** the last line of `tools/kbuild.sh`.
2. **`MemAvailable` without networking up:** `tools/acsi-root-test.sh -o "cpu=16 cache=on"`.
   `KERNEL=FILE` in the environment tests another kernel.
3. **`MemAvailable` with `sl0` up:** `tools/slip-test.sh`, or `-k FILE` for another kernel.
4. **Is it usable?** `tools/shell-test.sh -v ext2` runs pipelines and a second terminal.
   `MemAvailable` alone doesn't show fragmentation; this and the installer test do.

Compare variants in their own output directory, so that the default build stays intact:

```sh
cp -a build/kbuild-st build/kbuild-try
# edit build/kbuild-try/.config
KBUILD_OUT=$PWD/build/kbuild-try tools/kbuild.sh        # must be an absolute path
tools/slip-test.sh -k build/kbuild-try/vmlinux.bin -d build/slip-try
```

**Read `MemFree` against `MemAvailable`.** A gap of several hundred KB means the kernel is holding
memory back, and no code has to go to get it.

## Diagnosing an allocation failure

The kernel's message names the size and the process:

```
nommu: Allocation of length 61440 from process 43 (exe) failed
```

The memory report after it has the line that decides it:

```
DMA: 17*4kB (U) 9*8kB (U) 5*16kB (U) 2*32kB (U) 0*64kB 0*128kB ... = 284kB
```

Here 284 KB are free, but the largest block is 32 KB, and the program needs 64 KB. **Free memory is not
the problem; contiguous memory is.**

- The inits set the console to `dmesg -n 4`, so most of the report doesn't reach the screen. Use `dmesg`
  afterwards, or `dmesg -n 8` before.
- `cat /proc/buddyinfo` shows the free blocks by size at any time.
- Failures come and go with fragmentation, so this looks like a flaky test. Run it several times
  before believing either result.

**What didn't help** when the installer failed this way: splitting the work into steps, `sync` between
them, and raising `min_free_kbytes` to 128. **What did:** making each process smaller.

## The levers

### In user space

- **A C library without threads** (`tools/uclibc-build.sh`). The toolchain's uClibc-ng puts thread tables
  and 4 KB stdio buffers into every program. Without threads and with 512-byte buffers:

  | | Before | After |
  | --- | --- | --- |
  | BusyBox block per process | 64 KB | 32 KB |
  | BusyBox file | 316,592 bytes | 280,480 bytes |
  | `slipup` | 75,112 bytes | 28,332 bytes |
  | `MemAvailable`, `sl0` up | 704 KB | 792 KB |

  Programs therefore can't use pthreads.
- **A smaller installer.** The kernel holds `INSTALL.CPI` and its unpacked files at the same time, so
  `userland/busybox-install.frag` switches off what an install doesn't need.
- **Small resident programs.** Anything that stays running costs its data block, and its whole text
  unless something else keeps that loaded. `sliphold` has no C
  library for that reason: 136 bytes.
- **Text that stays loaded.** A program with a large text may find no block for it later. `ssh-hold`
  keeps the SSH client's 126 KB mapped, and `mm/nommu.c` shares it with every new copy
  (`project/reference/ssh.md` § "Memory").
- **The stack** is 16 KB (`-s` of `busybox-build.sh`). An overflow without an MMU corrupts memory
  silently, so shrinking it is the last resort.

### In the kernel

| Lever | Patch | Effect |
| --- | --- | --- |
| `min_free_kbytes` 48 instead of 128 | 0010 | most of 232 KB; less cushion for interrupt-time allocations |
| TCP metrics: 16 slots instead of 8192 | 0010 | 32 KB |
| hash tables start at 4 buckets instead of 64 | 0010 | small, one table per protocol |
| no high-priority worker thread | 0010 | one thread |
| `INET_TABLE_PERTURB_ORDER=8` | 0011 | 255 KB |
| Reno as the only TCP congestion control | 0011 | small |
| 256 IP ident buckets instead of 2048 | 0014 | 14 KB |

- **Workqueue rescuers stay**, although nugget-linux drops them: writing back to the ACSI disk may
  need them to make progress when memory is short.
- **Out of memory returns an error** instead of hanging (patch 0012). The OOM killer waited for a lock
  that the starting program held. A program that doesn't fit now fails with ENOMEM.
- **A row of free pages is enough** (patch 0022), when no aligned power-of-two block is free. `ssh` failed
  to load 124 KB with 236 KB free in a row across a 128 KB boundary. Reading `/proc/buddyinfo` you
  therefore see less than a program can get.
- **Large blocks get the whole page cache freed** (patch 0021). Without compaction the page allocator
  stops after one round. This doesn't help when the kernel's own small allocations are in the way.
- **Smaller page blocks don't help:** with `CONFIG_PAGE_BLOCK_MAX_ORDER=5`, to keep kinds of pages
  apart, BusyBox no longer started.

### Where to look first

1. The boot log's `hash table entries` lines: each names a table and its size.
2. `MemFree` against `MemAvailable`: the reserves.
3. What nugget-linux does for the same subsystem. It runs on a 4 MB Mac Plus.
4. Only then code size.

The networking item first did this in the opposite order and wrongly concluded that it couldn't fit
(`project/lessons.md` § "On a 4 MB machine a kernel's cost is what it holds back, not only its code").

## Checklist for a new kernel feature or applet

- [ ] `vmlinux.bin` before and after, for both kernels.
- [ ] `MemAvailable` before and after, with `tools/slip-test.sh`; at least 700 KB.
- [ ] `tools/release-test.sh` passes: at least 1,100 KB on the small kernel.
- [ ] `build/busybox/report.txt` still says one 32 KB block (order 3).
- [ ] `tools/shell-test.sh` passes on both roots.
- [ ] `tools/install-test.sh` passes: the installer is the tightest boot.
- [ ] No `allocation failure`, `nommu: Alloc` or `Out of memory` in any log, even when tests pass.
- [ ] The numbers are recorded in the item.
