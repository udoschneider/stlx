# Lessons Learned

> Orphan entries that didn't cluster into a dedicated reference doc. Each of these either stands alone, or is waiting for companion lessons to justify extraction. Once a group of lessons shares a topic, promote them into a reference doc and leave a pointer here.

Run `/prune-lessons` periodically to triage entries into references, code comments, or the bin.

Entries are grouped under a topic heading (`## Development Environment`, `## Testing`, …) and each lesson is an `###` heading phrased as the takeaway, not the symptom:

### A one-line title stating the rule, not the incident

The body explains what happened, why the obvious reading was wrong, and what to do instead. Keep the concrete detail — the specific error text, the exact command — because that is what makes the lesson findable later.

## Development Environment

### Compile a 68000 kernel with a uClinux-target gcc, never with the m68k-linux-gnu one

GCC's `m68k/linux.h` hard-codes `STRICT_ALIGNMENT 0` because every MMU m68k handles misaligned
accesses, so Debian's `gcc-m68k-linux-gnu` silently ignores `-mstrict-align` and turns a
`"--------"` initialiser into `move.l #imm,59(sp)`. A 68000 answers that with an address error;
the first stlx boot died in `pcpu_dump_alloc_info` before the banner. The crosstool-ng
`m68k-*-uclinux-uclibc` gcc with nugget-linux's one-line `uclinux.h` patch honours the flag and
calls `memset` instead. Test a toolchain with `__builtin_memset(p->a, 0x2d, 8)` on a `char a[]`
at offset 1 and look for `move.l` in the output. (From
`completed/20261203_first_boot_hatari_natfeats.md`.)

### Link 68000 user programs with libgcc's division helpers pulled in together

The crosstool-ng uClinux gcc (`with-cpu=68000`, one multilib) builds libgcc's `lb1sf68.S`
helpers so that `__modsi3` calls `__divsi3_internal` with a 16-bit pc-relative `bsr`. When the
linker pulls those objects out of `libgcc.a` one by one, as uClibc first needs them, they land
more than 32 KB apart and the link dies with `relocation truncated to fit: R_68K_PC16`. nugget-linux's
cure, now in `tools/userbuild.sh`: `-Wl,-u,__mulsi3,-u,__divsi3,-u,__udivsi3,-u,__modsi3,-u,__umodsi3`
forces all of them in at once and adjacent; `-msep-data` matches how the toolchain was built. The
same toolchain compiles the kernel and the TTP without this because neither links libgcc's
division helpers from an archive. (From `completed/20261203_acsi_host_driver.md`.)

## Kernel

### A custom initramfs list needs /root, or root= fails with -2 before the disk is even opened

The kernel mounts the `root=` device on `/root` inside the initramfs (`init/do_mounts.c`), then
pivots. The default cpio list (`usr/default_cpio_list`) has `dir /root 0700`; a hand-written
`CONFIG_INITRAMFS_SOURCE` list that lacks it produces `VFS: Cannot open root device ... error -2`
although the device, its partitions and the filesystem are all there, which sends you looking at
the driver. Add `dir /root 700 0 0` to the list. (From `completed/20261203_acsi_host_driver.md`.)

### Do not time hardware with udelay() on this platform; count bus accesses

With HZ=50 and `loops_per_jiffy` calibrated to 6304 on the 16 MHz Mega STE, the 68000 version of
`__const_udelay` (`asm/delay.h`, no 32x32->64 multiply) computes `loops_per_jiffy >> 11` = 3, so
`udelay(20)` becomes about 6 loop iterations, under 2 us. A device that needs the 15 us TOS waits
between DMA mode writes would be driven out of spec without any error message in Hatari, which
needs no delay at all. Wait by reading a hardware register a known number of times instead (each
access is a fixed number of bus cycles), as `acsi_settle()` does, and remember that the loop runs
twice as long at 8 MHz. (From `completed/20261203_acsi_host_driver.md`.)

### On a 68000 the timer tick is the budget: profile it before anything else

Linux's tick (timekeeping with its shadow-timekeeper copies, PELT, EEVDF) cost about 165k
cycles on the Atari ST with the generic 64-bit helpers; at HZ=100 a 16 MHz 68000 did nothing but
service its own tick and init never got past the second initramfs entry. The fixes were
nugget-linux's `arch/m68k/lib` helpers (`__muldi3` from one `mul_u32_u32`, a 68000 `__div64_32`)
and the lowest HZ the hardware timer gives (50 here, 25 on nugget and Mackerel). Hatari's
`profile on` / `profile save` with `nm` symbols, aggregated per function, shows this in one run;
inclusive call-graph numbers across interrupts are not trustworthy, use per-address totals.
(From `completed/20261203_first_boot_hatari_natfeats.md`.)

### A TOS program needs no TOS toolchain: gcc -mpcrel plus a 28-byte header

The uClinux `m68k-*-uclinux-uclibc-gcc` with `-m68000 -mpcrel` emits only `R_68K_PC16`
relocations, so a program linked flat at 0 runs wherever GEMDOS loads it and needs no TOS
relocation table: `tools/mkprg.py` just prepends the `0x601a` header with text/data/bss sizes and
an explicit empty relocation table (one zero longword; some TOS versions ignore ABSFLAG). The
limits are built into the flag: no pointers in initialised data and under 32 KB of pc-relative
reach, so fail the build on any `R_68K_32` left in the linked ELF. Link with `ld.real` and libgcc,
not the gcc driver, which goes through elf2flt. (From `completed/20261203_ttp_kernel_loader.md`.)

## Emulation

### Hatari autostarts only through its GEMDOS emulation; on a disk image, write the INF yourself

Hatari's `--auto C:\PROG.TTP` serves TOS a virtual desktop INF file, but only when GEMDOS HD
emulation (`--harddrive`) is on. Booting an ACSI image alone (`--acsi 0=img`) sits at the desktop.
Put a real `EMUDESK.INF` (EmuTOS) with `#Z 01 C:\PROG.TTP@` into the image's root instead, which
is what a real machine would do anyway. Program arguments still arrive through the
`hatari-prg-args` breakpoint chain (`b GemdosOpcode = 0x4B && OsCallParam = 0x0`, then `b pc =
text`, write `basepage+0x80`), which works on ACSI as well; TOS caps them at 126 bytes. (From
`completed/20261203_ttp_kernel_loader.md`.)
