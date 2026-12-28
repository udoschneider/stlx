# Boot handoff: loader to kernel

How a loader hands the Atari ST no-MMU kernel the machine. The TOS-side
`LINUX.TTP`, or `NETLINUX.TTP` for the kernel with networking (`loader/`), implements the loader side; `arch/m68k/68000/head.S`
and `arch/m68k/68000/atarist/config.c` in the kernel patches implement the
kernel side. This replaces nothing from the MMU Atari kernel: there is no
`bootinfo` chain, and the no-MMU `setup_no.c` conventions apply (`_ramend`,
`command_line`, `initrd_start`/`initrd_end`).

## Entry state

- The kernel image `vmlinux.bin` (text and data, no bss) is copied whole to
  its link address, `CONFIG_KERNELBASE` (0x1000). The kernel clears its own
  bss, which follows the image in memory.
- The CPU is in supervisor mode with interrupts masked: `SR = $2700`.
- All MFP interrupt sources are disabled (`IERA = IERB = 0`), the ST DMA
  controller is idle, no timer is running that the kernel does not start
  itself. The loader leaves the Shifter, the ACIAs and the TOS system
  variables ($400-$7FF) as TOS set them; the kernel does not depend on them,
  except that `mach_reset` restarts through `_sysbase` ($4F2) when it looks
  valid.
- `d0 = 0x53544C58` ("STLX") and `a0` points at the handoff block below.
  Any other `d0` means no handoff: the kernel then uses `CONFIG_RAMSIZE` for
  the end of RAM and `CONFIG_BOOTPARAM_STRING` for the command line. This is
  the Hatari debugger path (`tools/hatari-boot.sh`: `loadbin`, `r pc`, `r sr`).
- `PC = CONFIG_KERNELBASE`. Nothing is on the stack; the kernel sets its own.

## Handoff block (version 1)

Eight big-endian longwords, longword aligned, anywhere in RAM that the kernel
image and its bss do not cover (see "Placement").

| Offset | Field          | Meaning |
| ------ | -------------- | ------- |
| 0      | `magic`        | `0x53544C58`, "STLX"; same value as `d0` |
| 4      | `version`      | 1 |
| 8      | `ram_end`      | first address past RAM: TOS `phystop` ($42E) |
| 12     | `screen`       | TOS screen base (`_v_bas_ad`, $44E), 0 if unknown |
| 16     | `cmdline`      | address of a NUL-terminated kernel command line, 0 for none |
| 20     | `initrd_start` | first byte of an initramfs cpio in RAM, 0 for none |
| 24     | `initrd_end`   | first byte past it, 0 for none |
| 28     | `machine`      | the `_MCH` cookie (0 = ST, 0x10000 = STE, 0x10010 = Mega STE), 0 if there is no cookie jar |

The first three fields never move or change meaning. A later version appends
fields; the kernel reads the fields it knows and prints the version it saw.

What the kernel does with it (`config_BSP`, before any memory is allocated):

- `_ramend = ram_end`, set in `head.S` before anything else runs. The kernel
  owns all RAM from `CONFIG_RAMBASE` to `ram_end`.
- `screen`: the 32 KB at `screen` are reserved (`memblock_reserve`) so the
  display keeps showing whatever TOS left there until the text
  console takes over, and the kernel inverts the top 16 scan lines at once
  as a sign of life for a machine without NatFeats. On TOS the screen is
  the top 32 KB below `phystop`. In hi-res the console allocates
  a screen of its own (64 KB), points the Shifter at it and frees these 32 KB;
  on a colour monitor they stay reserved.
- `cmdline`: copied into the kernel's `command_line` (truncated at
  `COMMAND_LINE_SIZE`, 256 bytes), and it **replaces** `CONFIG_BOOTPARAM_STRING`,
  which is the fallback when no handoff is present, and also when the handoff's
  line is empty. The loader passes the typed line, or the joined lines of
  `LINUX.CFG` (`NETLINUX.CFG`) when nothing was typed (of the named file when the typed line
  is one word without `=`, such as `INSTALL.CFG`), and appends one word of its own,
  `stlxdir=/FOLDER`: the directory it was started from in Unix form without
  the drive (`/` for the root directory). The kernel does not know the word
  and hands it to init as an environment variable, which is how the
  installer finds ROOT.TGZ and LINUX.CFG next to the loader. So the line is
  never empty, and the loader refuses a line that would not fit in 255
  characters with the word appended.
- `initrd_start`/`initrd_end`: reserved and handed to `populate_rootfs`, which
  unpacks the cpio into the rootfs on top of the built-in initramfs, then
  frees the memory. Both zero: no initrd. The kernel frees whole pages, from
  `initrd_start` rounded down to `initrd_end` rounded up, so the loader must
  give the initrd its own pages: `LINUX.TTP` starts it page aligned.
- `machine`: printed, and kept for drivers that need to tell an STE from an ST.

## Placement

The kernel's RAM footprint at entry is the image plus its bss (the bss size is
not in `vmlinux.bin`; it is a few tens of KB). The block, the command line and
the initrd must lie outside `[CONFIG_KERNELBASE, CONFIG_KERNELBASE + image +
bss)`. The convention, and what `LINUX.TTP` does, is the top of RAM, directly
under the screen: the last 4 KB page below the screen holds the copy stub, the
block and the command line; the initrd, if any, sits page aligned directly
below that page. The kernel copies the command line out before the memory
becomes free RAM, so after `config_BSP` nothing in the block is referenced.

`LINUX.TTP` refuses to run when the kernel image plus 256 KB of headroom for
bss and early allocations would reach the initrd or the stub page, and when
`phystop` is below 4 MB.

## Why registers, and why no bootinfo

A `struct bootinfo` chain is what `bootstra.tos` builds for the MMU kernels,
parsed by `setup_mm.c`, which a no-MMU kernel does not compile. `setup_no.c`
expects `_ramend` from the configuration and the command line from
`CONFIG_BOOTPARAM` or a u-boot style register handoff; this is the latter,
shaped like it (a block in high RAM, pointer in a register) with a magic value
so the debugger path needs no loader.
