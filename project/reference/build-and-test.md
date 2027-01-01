# Building, testing and releasing

From a fresh clone to a tested release, the way to change the kernel, and which test proves what. The
README has the short list of scripts; every script prints its options with `-h` or in its header.

## What the host needs

- Podman, and an internet connection for the first build. Everything compiles in the container.
- For the tests: Hatari and Python 3.
- For disk images and the distribution: `mtools`, `mkdosfs`, `e2fsprogs`, `zip`, `unzip`, `curl`, and
  Hatari's `atari-hd-image` and `hmsa`.
- For networking tests: `libslirp0`; for `tools/ssh-test.sh` also `openssh-server`.

## Building

**Once per machine:** the container image and the toolchain, as in `docker/README.md`. The toolchain
lives in the podman volume `stlx-xtools`.

**Then:**

```sh
tools/build-all.sh          # everything, into build/release/ and build/dist/
tools/fetch-emutos.sh       # the ROM for Hatari, once
```

`build-all.sh` stops at the first failure and names the step; its log is `build/release/build.log`.

| Step | Script | Result |
| --- | --- | --- |
| kernel source | `tools/fetch-kernel.sh` | `build/linux`, branch `atarist` |
| kernel without networking, `VMLINUX.BIN` | `tools/kbuild.sh` | `build/kbuild-st/vmlinux.bin` |
| kernel with networking, `NETLINUX.BIN` | `tools/kbuild.sh -n` | `build/kbuild-net/vmlinux.bin` |
| loaders | `tools/ttpbuild.sh` | `build/loader/LINUX.TTP`, `NETLINUX.TTP` |
| C library without threads | `tools/uclibc-build.sh` | `build/uclibc/sysroot` |
| programs | `tools/userbuild.sh` | `build/userland/` |
| SSH client | `tools/dropbear-build.sh` | `build/dropbear/` |
| BusyBox, shell and installer | `tools/busybox-build.sh`, twice | `build/busybox`, `build/busybox-install` |
| root and installer images | `tools/mkroot.sh` | `ROOT.TGZ`, `INSTALL.CPI` |
| disk image | `tools/mkacsi-image.sh` | `disk.img` |
| zip and floppies | `tools/dist.sh` | `build/dist/` |

`tools/userbuild.sh` and `tools/busybox-build.sh` build the C library themselves if it is missing.

### The second compiler

`STLX_CC=gcc68k` in front of a script builds or tests with joolzg's patches for the 68000 in GCC. Without it
nothing changes: releases use the stock compiler.

```sh
tools/toolchain-build.sh gcc68k          # once, about 25 minutes
STLX_CC=gcc68k tools/build-all.sh        # everything, into build/gcc68k/
STLX_CC=gcc68k tools/release-test.sh     # a test of that build
```

- `tools/cc.sh` is the whole switch: it sets the podman volume and the output directory. Every script that builds
  or tests sources it, so the two compilers' files never mix. The kernel source, the downloaded
  BusyBox source and EmuTOS are shared.
- **Which compiler made this?** `COMPILER` in the output directory, `COMPILER.txt` in the release, and the
  kernel's own `Linux version` line. Packages get `-gcc68k` in their names.
- A newer version of the patches: change `docker/gcc68k/COMMIT` and `SHA256SUMS`, then
  `tools/toolchain-build.sh -f gcc68k` and all tests.
- To compare two compilers: `tools/speed-test.sh` and `tools/kunit-test.sh`.

### The C library

The toolchain comes with a uClibc-ng that has threads. Programs don't link against that one:
`tools/uclibc-build.sh` builds the same version, 1.0.54, without threads into its own sysroot, from a
tarball with a pinned checksum. `-f` rebuilds it. Why:
`project/reference/memory-on-4mb.md` § "The levers".

A program in `userland/` with the line `stlx-build: nostdlib` in its comment is linked without any C
library (`sliphold.c`). Such a program must not touch data.

## Changing the kernel

The kernel is the commit in `BASE` plus the patches in `kernel/patches/`. The patches are generated:
never edit them by hand.

1. Edit in `build/linux`, on the branch `atarist`.
2. Build **both** kernels: `tools/kbuild.sh` and `tools/kbuild.sh -n`. They share `atarist_defconfig`, which
   has networking; the first switches `CONFIG_NET` off and nothing else. `KBUILD_OUT`, if set, must be an **absolute** path.
3. Test.
4. Commit in `build/linux`, one topic per commit. The commit message becomes the patch's description.
5. Run `tools/export-patches.sh`, then commit `kernel/patches/` in this repository.

- **`build/linux` is not in git here.** Work that isn't exported exists only on this machine.
- **`fetch-kernel.sh` leaves an existing `build/linux` alone** once it has patches applied. After
  pulling new patches, move your own unexported commits to safety, delete `build/linux` and run
  it again.
- Default options go into `arch/m68k/configs/atarist_defconfig`. `kbuild.sh` reads it again when it is
  newer than the build's `.config`.

| Patch | What |
| --- | --- |
| 0010 | smaller reserves and tables |
| 0011 | IPv4, SLIP and CSLIP |
| 0012 | a program that doesn't fit gets ENOMEM instead of hanging the machine |
| 0013 | `slhc.c`: no odd-address access on a 68000 |
| 0014 | timers for `ping`, smaller IPv4 tables |
| 0015 | fbcon scrolls with one full-width move |
| 0016 | that move done with `movem` |
| 0017 | the default console: a text console driver that scrolls with the Shifter's base; fbcon and patches 0015 and 0016 are no longer built in |
| 0018 | programs run at IPL 2: no interrupt on every scan line |
| 0019 | 68000: no fair server, load averages or fast clocks; cheaper 64-bit products |
| 0020 | `HZ=25`, a tick on every other Timer C interrupt |
| 0021 | a program that needs a large block gets the whole page cache freed for it |
| 0022 | a program's memory can be any free pages in a row, not only an aligned block |

## Changing the userland

- **An applet:** a line in `userland/busybox.frag`. The installer's BusyBox starts from the same file, so
  switch the applet off in `userland/busybox-install.frag` unless an install needs it.
- **A change to BusyBox itself:** a patch in `userland/busybox-patches/`. `tools/busybox-build.sh` applies them
  and unpacks the source again when they change. The one there gives `hush` history and Tab completion,
  which BusyBox otherwise ties to job control.
- **A program:** `userland/<name>.c` is built by itself. To get it onto the disk, add it to
  `tools/mkroot.sh`.
- Afterwards read `build/busybox/report.txt`; see
  `project/reference/memory-on-4mb.md` § "The rule that matters most".

## Tests

All run headless in Hatari and exit with 0 when they pass. Times are from a 6-core PC with several
running at once.

| Test | Proves | Time |
| --- | --- | --- |
| `tools/hatari-boot.sh` | the kernel boots, without the loader | 1 s |
| `tools/slip-vj-test.py` | the bridge's header compression, without an ST | 1 s |
| `tools/floppy-test.sh` | the floppy set unpacks byte for byte | 20 s |
| `tools/release-test.sh` | both loaders boot the release's disk image; the small kernel's memory floor | 30 s |
| `tools/serial-test.sh -L` | login over the serial port | 25 s |
| `tools/serial-test.sh` | 64 KB each way over the serial port | 45 s |
| `tools/slip-test.sh` | networking, and the memory floor | 60 s |
| `tools/ssh-test.sh` | SSH from the keyboard, a wrong host key, the 68000 arithmetic | 5 min |
| `tools/install-test.sh` | the installer: ten runs, every refusal | 75 s in four parts |
| `tools/shell-test.sh` | the shell on both roots, at 16 and 8 MHz | 4 min |
| `tools/acsi-root-test.sh` | the root on an ACSI disk survives a reboot | |
| `tools/fbcon-test.sh` | the screen and the keyboard | |
| `tools/speed-test.sh` | nothing: it measures boot, programs, pipelines, file reading and the screen in the ST's own time | 25 s |
| `tools/kunit-test.sh 1`, `2` | the kernel's own tests, to compare two compilers | up to 35 min each |

### Which kernel a test boots

`slip-test.sh` and `ssh-test.sh` boot the kernel with networking, `release-test.sh` boots both, and all
others the one without. For the other kernel: `shell-test.sh -k build/kbuild-net/vmlinux.bin`, likewise
`serial-test.sh` and `slip-test.sh`.

### Running them side by side

Each test needs its **own work directory** (`-d`), or they overwrite each other's images. Five at a time
is fine on six cores:

```sh
tools/serial-test.sh      -d build/t-serial &
tools/serial-test.sh -L   -d build/t-login &
tools/slip-test.sh        -d build/t-slip &
tools/install-test.sh     -d build/t-inst-a -r "install boot2 boot3" &
tools/install-test.sh     -d build/t-inst-b -r "interactive marker" &
wait
tools/install-test.sh     -d build/t-inst-c -r "id extent redo" &
tools/install-test.sh     -d build/t-inst-d -r "xgm folder" &
tools/shell-test.sh -v ext2 -d build/t-ext2 &
tools/shell-test.sh -v xip  -d build/t-xip &
wait
```

With a bare `wait` the shell doesn't report failures: read each test's last line, or collect the exit
statuses.

**After a pass, search the logs anyway.** A test can pass although a program inside failed for memory:

```sh
grep -aH 'nommu: Alloc\|Out of memory\|panic\|allocation failure' build/t-*/*.log build/t-*/*/*.log
```

### Which tests after which change

| Changed | Run |
| --- | --- |
| kernel configuration or memory | all of them, and shell on both kernels |
| `userland/busybox*.frag`, the C library | shell, install, slip, serial `-L` |
| `userland/install.sh`, `acsipart.c` | install (`folder` checks both config files) |
| `slipup.c`, `sliphold.c`, `tools/slip-host.py` | slip (with `-N example.com` if online) |
| `userland/ssh.c`, `userland/dropbear/` | ssh, and `tools/dropbear-build.sh -H` |
| the serial driver | serial, serial `-L`, slip |
| the loader, `tools/build-all.sh` | release, install, floppy |
| `tools/dist.sh` | floppy |

### Known traps

- `floppy-test.sh` stops with exit 1 when `build/dist/` holds more than one floppy set. Name one:
  `-f build/dist/stlx-<version>-floppy`.
- `screen-text.py` finds the kernel's font from the repository's root: run it, and scripts that use
  `shell-drive.py`, from there, or no text on a screenshot is recognised.
- Hatari writes to disk images. Test on a copy of `build/release/disk.img`.
- Hatari can't show serial errors or real timing:
  `project/reference/serial-line.md` § "What Hatari can and can't show".

## Releasing

1. Commit first, and for a public release tag the commit (`git tag -a v0.1.0`). The version is `git describe`,
   and uncommitted changes add `-dirty` to every file name.
2. `tools/build-all.sh`.
3. All tests, as above, and the log search.
4. Take what you need:

| For | File |
| --- | --- |
| an ST with a hard disk | `build/dist/stlx-<version>.zip` |
| an ST with only a floppy drive | `build/dist/stlx-<version>-floppy/`, `.st` and `.msa` images |
| an SD card (ACSI2STM, UltraSatan) | `build/release/disk.img` |
| Hatari on a Mac, with networking | `tools/mac-package.sh` → `build/dist/stlx-mac-<version>.tar.gz` |

`mac-package.sh` packs the release that is already in `build/release/`, and doesn't rebuild it. The
archive's `BUILD.txt` has the checksums of the kernel and the disk image inside.

5. For a public release, push the commit and the tag, and attach the files to it with `gh release create`: the
   zip, the floppy directory and `disk.img` zipped, the Mac archive, `SHA256SUMS`, and the **sources**. The binaries
   are GPL and LGPL, so the patched kernel tree, this repository and the tarballs of BusyBox, uClibc-ng, Dropbear
   and EmuTOS go next to them.

`build/` is not in git. A release exists only where you copied it.
