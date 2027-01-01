# stlx: Linux on a no-MMU Atari ST

Mainline Linux on a plain 68000 Atari ST / STE / Mega STE: no MMU, 4 MB of
ST-RAM, booted from TOS. The goal is to see it boot, not to replace FreeMiNT.
Planning and decisions live in `project/workflow/`.

## Screenshots

Taken in Hatari: a Mega STE at 16 MHz with 4 MB and a monochrome monitor, EmuTOS 1.4.

| | |
|---|---|
| ![EmuTOS desktop with a window on drive C: the loaders, kernels and config files](docs/screenshots/desktop.png) | ![Kernel messages on the ST's screen, ending in the BusyBox shell prompt](docs/screenshots/boot.png) |
| The disk image on the TOS side: start `LINUX.TTP` or `NETLINUX.TTP` | The kernel log and the shell prompt |
| ![uname, /proc/cpuinfo, free and ls in the shell](docs/screenshots/shell.png) | ![slipup, ping and ifconfig over the serial port](docs/screenshots/network.png) |
| An MC68000, no MMU, no FPU | Networking over the modem port, with `NETLINUX.TTP` |
| ![The installer's partition table and its question for the target](docs/screenshots/installer.png) | ![The installer formatting the partition and unpacking the root](docs/screenshots/installed.png) |
| The installer lists the partitions | and writes only the one you choose |

## Download

The [latest release](https://github.com/udoschneider/stlx/releases/latest) has, for a
machine with 4 MB and a monochrome monitor:

| For | File |
|---|---|
| an SD card (ACSI2STM, UltraSatan) or Hatari | `stlx-<version>-disk.img.zip`: a 16 MB disk with Linux installed |
| an ST with a hard disk | `stlx-<version>.zip`: the installer's files, see "Installing on a machine" |
| files brought over by floppy, onto a hard disk | `stlx-<version>-floppy.zip`: 720 KB disks as `.st` and `.msa` images |
| Hatari on a Mac, with networking | `stlx-mac-<version>.tar.gz` |

Writing the disk image to a card erases the card.

## Kernel base

The kernel is Linux 7.3.5 as pinned by `BASE`:

    crmaykish/mackerel-linux 4fa7985a3433f5815a558b7a099d6498aa5cef9b

That commit ("Linux 7.3.5 baseline") is vanilla 7.3.5; it is the base that
[nugget-linux](https://github.com/ActionRetro/nugget-linux) (Mac Plus) builds
on, and the Mackerel boards on that repository's `mackerel` branch are the
reference for a 68000 board without an MMU. Our changes are the patch series
in `kernel/patches/`, applied on an `atarist` branch of `build/linux` by
`tools/fetch-kernel.sh`; `tools/export-patches.sh` regenerates the series
from that branch.

## Building

Everything compiles inside a container (`docker/`, podman or docker). The
first build also builds the container image.

```sh
tools/build-all.sh         # all of the below, in order, into build/release/:
                           # two loaders and kernels, INSTALL.CPI, ROOT.TGZ,
                           # README.TXT and disk.img; stops at the first failure
tools/toolchain-build.sh   # the cross compiler, once per machine; "gcc68k": a second one
                           # with joolzg's 68000 patches, used when STLX_CC=gcc68k is set
tools/fetch-kernel.sh      # clone the base at BASE, apply kernel/patches
tools/kbuild.sh            # kernel + first initramfs -> build/kbuild-st/vmlinux.bin;
                           # -n: with networking -> build/kbuild-net/vmlinux.bin
tools/ttpbuild.sh          # the TOS-side loaders -> build/loader/LINUX.TTP, NETLINUX.TTP
tools/fetch-emutos.sh      # EmuTOS 1.4 ROM for Hatari -> build/emutos/
tools/uclibc-build.sh      # uClibc-ng without threads -> build/uclibc/sysroot
tools/userbuild.sh         # user space (userland/) -> build/userland/<name>, bFLT
tools/hatari-ttp-boot.sh   # boot through LINUX.TTP in headless Hatari; exit 0
                           # when the banner and the given command line show
tools/hatari-boot.sh       # the same without the loader (debugger loadbin)
tools/mkacsi-image.sh      # ACSI image: Atari partition table, FAT boot
                           # partition, ext2 root partition
tools/acsi-root-test.sh    # boot twice from such an image with root on the
                           # ext2 partition; checks a file survives the reboot
tools/fbcon-test.sh        # the console: boot with console=tty0, type on the
                           # ST keyboard through Hatari's control socket,
                           # check the screenshot and the echoed line
tools/busybox-build.sh     # BusyBox (hush and the applets in userland/busybox.frag)
                           # -> build/busybox/busybox, a bFLT; prints its sizes
tools/mkroot.sh            # the root for the shell: the ext2 partition's
                           # content (-e), the same plus ROOT.TGZ (-t), the
                           # install initramfs INSTALL.CPI (-i), or the
                           # initramfs root (-x, the measured alternative)
tools/shell-test.sh        # the shell: boot from an ACSI image, type commands,
                           # read their output off screenshots, at 16 and 8 MHz
tools/serial-test.sh       # the modem port (ttyS0): 64 KB each way between a
                           # pty on the host and userland/sertest.c in Hatari,
                           # CRC-32 compared on both ends; -L logs in over it
tools/slip-test.sh         # networking: sl0 over CSLIP with tools/slip-host.py on
                           # a pty; ping, nc both ways, MemAvailable
tools/dropbear-build.sh    # the SSH client -> build/dropbear/
tools/ssh-test.sh          # ssh typed on the ST against this machine's sshd: keys,
                           # sessions, a wrong host key; the 68000 arithmetic
tools/install-test.sh      # the installer: install onto a blank LNX partition,
                           # boot the result twice, the interactive path, every
                           # refusal, an XGM chain; one exit code per case
tools/release-test.sh      # the release's disk.img booted by both loaders, and the
                           # memory that the kernel without networking promises
tools/mac-package.sh       # the release's disk image, EmuTOS, the networking
                           # bridge and the docs as one archive for a Mac
```

Both boot scripts take `-s shot.png` for a screenshot of the ST screen;
`tools/hatari-ttp-boot.sh -A` boots from an ACSI image instead of the GEMDOS
drive, `-I disk.img` from a prepared image (`-R` requires the root filesystem
to mount), `-i cpio` hands over an initramfs, `-m st -c 8` is the stock ST.
The kernel, the loader and user space are compiled with the crosstool-ng
uClinux toolchain, built once as described in `docker/README.md`.

How to change the kernel, which tests to run when, and how to make a release:
`project/reference/build-and-test.md`. What fits into 4 MB and how to measure
it: `project/reference/memory-on-4mb.md`.

## Booting on a machine

A release has two kernels for the same installed system, each with its own
loader:

| Start | Reads | Kernel | Available at the prompt |
|---|---|---|---|
| `LINUX.TTP` | `LINUX.CFG` | `VMLINUX.BIN`, without networking | about 1170 KB, a free block of 1 MB |
| `NETLINUX.TTP` | `NETLINUX.CFG` | `NETLINUX.BIN`, with networking and ssh | about 410 KB |

By hand, copy `LINUX.TTP` and `vmlinux.bin` (as `VMLINUX.BIN`) onto any medium TOS can
read and start the loader with, for example,

    kernel=VMLINUX.BIN -- console=tty0 console=nfcon debug=nfcon

in the desktop's parameter dialog. Options before `--`: `kernel=<file>` (the
loader's own kernel from the table if left out), `initrd=<cpio>`,
`addr=<hex>` (kernel link address, 0x1000), `cpu=8|16` and `cache=on|off`
(Mega STE only). Started with nothing typed, the loader reads the same
words from its config file in its folder (one or more lines, `#` comments); a
single word without `=`, such as `INSTALL.CFG`, names another such file.
The release ships `LINUX.CFG` and `NETLINUX.CFG` with the boot line and `INSTALL.CFG` with the
installer's. The loader needs 4 MB and says so otherwise. What it hands
the kernel is in `docs/boot-handoff.md`. On a real machine the kernel's
output appears on the screen once the text console is up (see
below); in Hatari it also arrives on the host through NatFeats.

## The console on the machine

With `console=tty0` on the kernel command line the kernel log is drawn on
the ST's hi-res screen (640x400, 80x25 with the 8x16 font, by a text console
driver that scrolls by moving the Shifter's base in a 64 KB buffer) and the IKBD keyboard is a Linux keyboard with the US layout (other
layouts through `loadkeys`, later). Give both consoles, the last one is
`/dev/console`:

    kernel=VMLINUX.BIN -- console=tty0 console=nfcon root=/dev/acsi0p2 rw rdinit=/none init=/init

On a colour monitor (ST low or medium resolution) there is no console on the
screen and the log stays on NatFeats. Before the console takes over, the
kernel inverts the top text row of the TOS screen the moment it has read the
loader's handoff: a bar and a frozen screen means the jump worked and the
kernel died before the console came up; no bar means the jump failed.

The mouse and the joysticks are switched off in the IKBD. A key held down
repeats (the input layer's soft repeat). Keys are received one byte at a
time through an ACIA with a one-byte buffer; the kernel keeps interrupts
off for up to 6 ms in its timer tick, so two IKBD bytes 1.3 ms apart can
lose one, which happens only on a very close key rollover and then releases
every key instead of leaving one repeating.

`tools/fbcon-test.sh` is the check: `tools/fbcon-drive.py` types through
Hatari's control socket (fast-forward off while typing), `tools/screen-text.py`
reads the screenshot by matching the kernel's own font glyphs, and
`userland/coninit.c` is the init that reads `/dev/tty0` and reports on the
NatFeats log.

## The shell

BusyBox 1.36.1 with hush (the only shell BusyBox offers without an MMU) and
42 applets (`userland/busybox.frag`: ls, cat, mount, free, dmesg, ps, grep,
vi, ping, nc, telnet and the rest) is one 286 KB bFLT. Tab completes commands
and paths, the arrow keys edit the line and recall the last 15. On this kernel a flat binary's text is
loaded into RAM once and shared by its processes when the file is on ext2,
and mapped in place when it comes from the initramfs, so
`tools/mkroot.sh` stages the root in two shapes:

- `-x`: `INITRD.CPI`, an initramfs with BusyBox, BusyBox init and an
  inittab that mounts `/proc` and the ACSI partition on `/root` and starts
  `-/bin/sh` on `/dev/tty0`. Put it next to `VMLINUX.BIN` and give the loader
  `initrd=INITRD.CPI`; no `root=`.
- `-e`: the content of the ext2 partition with BusyBox and `/init` =
  `userland/stlxinit.c`, a small init that mounts `/proc`, starts the shell on
  `/dev/tty0` and starts it again when it exits (BusyBox init as PID 1 would
  be a third resident copy of the text). Boot with `root=/dev/acsi0p2 rw
  rdinit=/none init=/init`. **This is the root the installer writes** (the
  installer item's decision: 5 s faster to boot at 16 MHz, 10 s at 8 MHz,
  than reading the initrd through TOS, and the root is the partition); `-t`
  stages it and packs it as `ROOT.TGZ`. The initramfs shape stays as the
  measured alternative; it isn't installed, but `tools/shell-test.sh` tests
  both.

Both inits set the console log level to 4 (`dmesg -n 4`): a kernel message
drawn on the screen while a key arrives loses the key's byte, and the first
such message, `random: crng init done`, is fed by the first keystrokes.
`poweroff` and `reboot` work from the prompt. The decision between the two
shapes and their numbers are in `project/workflow/`, the BusyBox item.

## The serial port

The modem port is `/dev/ttyS0` (the MFP's USART, 50 to 19200 baud, RTS/CTS).
With `getty=ttyS0` on the kernel command line (in `LINUX.CFG` or `NETLINUX.CFG`) init runs a
getty on it at 19200 8N1, and `root` logs in without a password. Without
the word the port is free for other programs. `sertest` on the root and
`tools/serial-xfer.py` on a PC measure a transfer over a null-modem cable;
the commands, the cable and the error counts are in
`project/reference/serial-line.md`.

In Hatari, `tools/serial-term.py [LINK]` is the terminal: it makes a pty,
links its slave at LINK (default `/tmp/stlx-serial`) and connects your
terminal to it; start Hatari afterwards with `--rs232-in LINK --rs232-out
LINK`. Ctrl-] quits.

## Networking

IPv4 over CSLIP on the modem port, as a client: `ping`, `nc`, `telnet` and `ssh`.
Start Linux with `NETLINUX.TTP`. On the ST, `slipup` brings up `sl0` (19200 baud, RTS/CTS; `-n` without, `-p`
plain SLIP), sets the default route and leaves the small `sliphold` behind to
keep the port open. It can't share the port with `getty=ttyS0`.

On the other end runs `tools/slip-host.py`, user-mode NAT with libslirp
(`apt install libslirp0`, on a Mac `brew install libslirp`): no root and no
kernel SLIP, on Linux and macOS. For Hatari it makes a pty as
`serial-term.py` does (default `/tmp/stlx-serial`; start it first, then
Hatari with `--rs232-in` and `--rs232-out`); for a real port, `--device
/dev/ttyUSB0 --rtscts`. The ST is 10.0.2.15. The gateway 10.0.2.2 answers
ping, and a connection to it reaches the PC's own 127.0.0.1. 10.0.2.3 is the
name server, already in the root's `/etc/resolv.conf`.

Step by step for Hatari, a Mac and a real machine, with troubleshooting:
`project/reference/networking.md`. In `ifconfig sl0`, `overruns` counts
compressed packets, not errors.

The network stack costs every boot about 0.75 MB of the 4 MB, whether it is
used or not; `MemAvailable` with `sl0` up is about 790 KB.

### SSH

`ssh user@host` works once `sl0` is up; `ssh-keygen` makes an Ed25519 key. It
is Dropbear's client with its arithmetic rewritten for the 68000: logging in
and running a command takes 47 s at 16 MHz and 89 s at 8 MHz, in Hatari. The first use asks you to
type some keys, because an ST has no other source of random numbers. Details,
limits and the memory it needs: `project/reference/ssh.md`.

## Installing on a machine

The disk layout is TOS's business, the installer's is one partition. With a
TOS partitioning tool (CHZPart, HDDRIVER, ICD) make a partition typed `LNX`
(2 MB or more), copy the files (not `disk.img`) from `build/release/` onto a TOS partition of 8 MB or more (the
size from which Linux reads it as FAT16), and start `LINUX.TTP` with
the one word

    INSTALL.CFG

The installer (`userland/install.sh`, PID 1 of the install initramfs) lists
every ACSI disk's partitions as the kernel numbers them, with id, size and
what the first blocks hold, asks for the target, refuses anything whose id
is not `LNX` or `RAW` (a `force` on the command line cannot override that),
anything running past the device and any table on which it and the kernel
disagree, asks before writing over an existing filesystem, counts down 5 s,
then `mkfs.ext2 -L stlxroot`, `gunzip -c ROOT.TGZ | tar -x`, `install.log`,
sync, and `/etc/stlx-installed` last, so a root without the marker is an
interrupted install, which it offers to redo. It mounts again read-only and
checks `/init` and the marker before saying "done". On an error it says why
and drops to a shell; it never writes outside the target partition, and the
TOS partition is mounted read-only. `install=acsi0p2,force` on the kernel
command line runs it unattended (the Hatari test). `userland/acsipart.c`
reads the AHDI root sector the way `block/partitions/atari.c` does (XGM
chains included, ICD tables untested) and cross-checks every slot against
`/proc/partitions`, because the kernel without sysfs exposes sizes only.
`build/release/README.TXT` has the same steps in TOS terms; `disk.img` is
the SD-card path with the root already installed.

The kernel reads FAT (`MSDOS_FS`, 8.3 names, codepage 437 and iso8859-1) for
this: +66 KB of kernel.

## Root on an ACSI disk

The kernel drives hard disks on the ACSI port (the Mega STE's internal disk
too) as `/dev/acsi<target>`, partitions `/dev/acsi<t>p<n>`, and reads the
Atari (AHDI) partition table. `tools/mkacsi-image.sh disk.img BOOTDIR
ROOTDIR` makes an image with a FAT boot partition (`LINUX.TTP`,
`VMLINUX.BIN`, an `EMUDESK.INF` autostart for Hatari) and an ext2 root
partition from `ROOTDIR`; on a real disk the same layout comes from any
AHDI-compatible partitioner with the Linux partition typed `LNX`. Boot with

    kernel=VMLINUX.BIN -- console=nfcon root=/dev/acsi0p2 rw rdinit=/none init=/init

`rdinit=/none` names a file the built-in initramfs does not have, so the
kernel ignores the initramfs's `/init` and mounts `root=` (it prints one
line that it ignored the option). The first user-space program on such a
root is `userland/rootinit.c`; `tools/acsi-root-test.sh` boots the whole
thing twice and checks the file it writes is still there.

## Layout

| Path | What |
|---|---|
| `BASE` | the kernel commit we build on |
| `kernel/patches/` | the Atari ST platform: `arch/m68k/68000/atarist/`, Kconfig, `atarist_defconfig` (ext2, FAT read, no sysfs), `drivers/block/atari_acsi.c`, `drivers/video/console/atarist_con.c` (the console), `drivers/video/fbdev/atarist_fb.c` (its fbdev predecessor, not built), `drivers/input/keyboard/atarist_kbd.c`, `drivers/tty/serial/atarist_mfp.c` |
| `initramfs/` | the first `/init` (assembly, no libc) and the initramfs list |
| `userland/` | user-space programs built with uClibc-ng as bFLT (`rootinit.c`, `coninit.c`, `stlxinit.c`, `acsipart.c`, `sertest.c`, `slipup.c`, `sliphold.c`, `ssh.c`), Dropbear's patch and options (`dropbear/`), the installer `install.sh`, and the BusyBox configurations `busybox.frag` (the shell) and `busybox-install.frag` (the installer's extra applets) |
| `loader/` | `LINUX.TTP` and `NETLINUX.TTP`, the TOS program that loads a kernel and jumps |
| `docs/` | `boot-handoff.md`: what the loader hands the kernel; `screenshots/`: the pictures above |
| `tools/` | fetch, build and boot scripts |
| `docker/` | the build container and toolchain recipe |
| `build/` | everything fetched or built; not in git |
| `project/reference/` | how-to and background: networking, SSH, the serial line, memory, building and testing |
| `project/workflow/` | the idea pipeline: thoughts, backlog, active, completed |
