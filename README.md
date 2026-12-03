# stlx: Linux on a no-MMU Atari ST

Mainline Linux on a plain 68000 Atari ST / STE / Mega STE: no MMU, 4 MB of
ST-RAM, booted from TOS. The goal is to see it boot, not to replace FreeMiNT.
Planning and decisions live in `project/workflow/`.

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
tools/fetch-kernel.sh      # clone the base at BASE, apply kernel/patches
tools/kbuild.sh            # kernel + first initramfs -> build/kbuild-st/vmlinux.bin
tools/ttpbuild.sh          # the TOS-side loader -> build/loader/LINUX.TTP
tools/fetch-emutos.sh      # EmuTOS 1.4 ROM for Hatari -> build/emutos/
tools/hatari-ttp-boot.sh   # boot through LINUX.TTP in headless Hatari; exit 0
                           # when the banner and the given command line show
tools/hatari-boot.sh       # the same without the loader (debugger loadbin)
```

Both boot scripts take `-s shot.png` for a screenshot of the ST screen;
`tools/hatari-ttp-boot.sh -A` boots from an ACSI image instead of the GEMDOS
drive, `-i cpio` hands over an initramfs, `-m st -c 8` is the stock ST. The
kernel, the loader and user space are compiled with the crosstool-ng uClinux
toolchain, built once as described in `docker/README.md`.

## Booting on a machine

Copy `LINUX.TTP` and `vmlinux.bin` (as `VMLINUX.BIN`) onto any medium TOS can
read and start the loader with, for example,

    kernel=VMLINUX.BIN -- console=nfcon debug=nfcon

in the desktop's parameter dialog. Options before `--`: `initrd=<cpio>`,
`addr=<hex>` (kernel link address, 0x1000), `cpu=8|16` and `cache=on|off`
(Mega STE only). The loader needs 4 MB and says so otherwise. What it hands
the kernel is in `docs/boot-handoff.md`. On a real machine the kernel is
silent until it has a console driver for the hardware; in Hatari its output
arrives on the host through NatFeats.

## Layout

| Path | What |
|---|---|
| `BASE` | the kernel commit we build on |
| `kernel/patches/` | the Atari ST platform: `arch/m68k/68000/atarist/`, Kconfig, `atarist_defconfig` |
| `initramfs/` | the first `/init` (assembly, no libc) and the initramfs list |
| `loader/` | `LINUX.TTP`, the TOS program that loads the kernel and jumps |
| `docs/` | `boot-handoff.md`: what the loader hands the kernel |
| `tools/` | fetch, build and boot scripts |
| `docker/` | the build container and toolchain recipe |
| `build/` | everything fetched or built; not in git |
| `project/workflow/` | the idea pipeline: thoughts, backlog, active, completed |
