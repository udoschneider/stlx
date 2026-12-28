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

### tmux `prefix ]` pastes the newest unnamed buffer; hand text over with `load-buffer` without `-b`

`paste-buffer` without `-b` (what `prefix ]` runs, here as `paste-buffer -p`) takes the most
recent *automatic* buffer and skips named ones, although `list-buffers` lists a fresh named
buffer first. Reproduced on tmux 3.6: after `load-buffer -b name FILE`, a plain `paste-buffer`
into a scratch pane delivered the previous unnamed buffer (69 bytes), after `load-buffer FILE` it
delivered the file (8813 bytes, identical). So to put a prompt where the maintainer's `prefix ]`
finds it: `tmux load-buffer -w FILE`, no name; `-w` also offers it to the terminal's clipboard
(OSC 52, `set-clipboard on`, iTerm2 over ssh here). The named-plus-unnamed duplicates in the
buffer list are earlier sessions that got it right by accident. (From the fbcon console
session, 2026-12-03.)

### BusyBox's kconfig ignores most of a KCONFIG_ALLCONFIG fragment; splice it into .config and run oldconfig

BusyBox 1.36.1 carries an old kconfig whose `allnoconfig` runs the configurator twice (so that a
`select` cannot leave its parent on), and the second pass resets nearly every symbol a
`KCONFIG_ALLCONFIG` fragment had set: 8 of 80 lines survived, silently. `make allnoconfig`,
then replace the fragment's symbols in `.config` and append the fragment
(`tools/splice-config.py`), then `yes "" | make oldconfig`, and check every fragment line is in
the result (`grep -xF`), because a misspelt symbol vanishes without a word. nugget-linux does the
same with the kernel's `merge_config.sh`. (From the BusyBox item, 2026-12-03.)

### debugfs's mknod takes a name in its working directory, not a path

`debugfs -w -R "mknod dev/console c 5 1" img` creates an entry literally called `dev/console` in
the root directory (`ls -l` shows it there, with the slash); `dev` stays empty and nothing
complains. The ACSI root never noticed because the kernel opens `/dev/console` from the built-in
initramfs before it pivots to the partition. Use a command file with `cd dev` first, then
`mknod console c 5 1`, and read `ls -l dev` back. `mke2fs -d` also keeps the host's uid and gid on
every copied entry (`-E root_owner` is the root inode only); `sif PATH uid 0` in the same file
fixes that. (From the BusyBox item, 2026-12-03.)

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

### Mask the HBL for programs too, not only for the kernel; a profile's call count shows what its cycles hide

`ALLOWINT` keeps the kernel at IPL 2, but `start_thread()` left programs at IPL 0, and a system
call inherits the caller's level. From the first boot until 2026-12-27 the HBL interrupted them on
every scan line for a bare `rte`: 36 % of the time of a computing loop on an 8 MHz ST. The `rte`
was only 3 % of the profile, because the exception entry is billed to the interrupted code; the
102,125 calls in 4 s gave it away, and so did a loop of known length taking longer than its cycles.
A vector parked on an `rte` is not free: raise the IPL in the saved SR. (Patch 0018;
`thoughts/20261203_tick_and_wakeup_cost.md`.)

### A TOS program needs no TOS toolchain: gcc -mpcrel plus a 28-byte header

The uClinux `m68k-*-uclinux-uclibc-gcc` with `-m68000 -mpcrel` emits only `R_68K_PC16`
relocations, so a program linked flat at 0 runs wherever GEMDOS loads it and needs no TOS
relocation table: `tools/mkprg.py` just prepends the `0x601a` header with text/data/bss sizes and
an explicit empty relocation table (one zero longword; some TOS versions ignore ABSFLAG). The
limits are built into the flag: no pointers in initialised data and under 32 KB of pc-relative
reach, so fail the build on any `R_68K_32` left in the linked ELF. Link with `ld.real` and libgcc,
not the gcc driver, which goes through elf2flt. (From `completed/20261203_ttp_kernel_loader.md`.)

### An edge-triggered MFP over a level line: drain until the line is high, on the IRQ bit, not RDRF

The IKBD and MIDI ACIAs pull MFP GPIP 4 low for as long as either has data, and the MFP
interrupts on the edge. A handler that stops reading while a byte is still in the data register
leaves the line low and never sees another edge: the keyboard is dead until reset. After an
overrun the 6850 (and Hatari's model of it) no longer shows `RDRF` in the status while IRQ
stays asserted, so the loop condition must be the IRQ bit of both ACIAs, reading the data
register whenever it is set. atakeyb.c's `repeat:` label is the same lesson in the MMU kernel.
(From `completed/20261203_fbcon_st_console.md`.)

### Keep an MFP handler to microseconds: the ACIA buffers one byte and a wakeup costs 60k cycles

Every MFP source arrives at CPU level 6, so one handler blocks all the others for its
duration, and the IKBD sends the next byte 1.3 ms after the last into a one-byte buffer.
Delivering a key to the VT from the interrupt handler took 7-8 ms at 16 MHz: `input_sync` runs
the VT's `kbd_keycode`, whose `tty_flip_buffer_push` and `schedule_console_callback` each wake
an idle kworker, and a wakeup is some 60k cycles on this kernel (bisected with Timer C counts,
81 µs each). Move bytes into a FIFO in the handler and feed the input layer from a tasklet; the
same split applies to any device whose bytes come faster than the kernel's scheduler can act.
The tick itself is 4-6 ms at 16 MHz with interrupts off, so two bytes 1.3 ms apart can still
lose one; make that a lost key, never a stuck one. (From `completed/20261203_fbcon_st_console.md`.)

### Masking an MFP source loses the request being serviced: after unmasking, poll the register

The MFP clears a request in IPR when the CPU acknowledges it (automatic EOI). A masked request
that is still pending stays in IPR and fires when IMRA is unmasked again. The one being
serviced is already gone. So a handler that masks its own source to stop a buffer from
overflowing, and leaves the device's byte unread, gets no interrupt when the buffer drains and
the source is unmasked: the byte sits in the USART, and a device that waits for the read before
sending again (Hatari's RS232, a paced sender) stalls for good. Whoever unmasks has to check
the status register (RSR's BF) itself and serve the byte, with interrupts off. Found in the
MFP serial driver when a 64 KB transfer stalled at 43 KB; Hatari's IMR emulation was blamed
first and was right. (From `completed/20261227_mfp_serial_tty.md`.)

### On a 4 MB machine a kernel's cost is what it holds back, not only its code: compare `MemFree` with `MemAvailable`

Sizing networking by code alone gave "can't fit, 210 KB short", and the conclusion was wrong. The
default `min_free_kbytes` (128 KB) and the watermarks above it held back some 230 KB, one hash table
took 256 KB and another 32 KB, and idle workqueue rescuers cost about 11 KB each. A gap of 300 KB
between `MemFree` and `MemAvailable` is the hint. Read the boot log's "hash table entries" lines,
then see what nugget-linux does for the same subsystem before declaring a limit. (From
`completed/20261227_slip_networking.md`.)

### "Out of memory" with 284 KB free means no contiguous block: shrink the process, not the workload

A no-MMU program starts only if one power-of-two block holds its data, bss and stack. The toolchain's
threaded uClibc put about 32 KB of tables and buffers into each, so BusyBox needed 64 KB at once and
failed under fragmentation, on and off, which looks like a flaky test. Reordering the work, `sync` and
`min_free_kbytes` did nothing; a C library without threads halved the block and everything passed.
Read the "Normal/DMA: n*4kB ..." line of the failure report before trying cures. (From
`completed/20261227_slip_networking.md`.)

### When a contiguous allocation fails, print the page map before trying cures

`ssh` found no 128 KB after init had loaded BusyBox's text a moment earlier than before. Writing dirty
pages out, retrying and dropping the slab caches were each a plausible cure and did nothing. One
character per page at the moment of failure (free, slab, page cache, other) showed 236 KB free in a row,
across a 128 KB boundary: the buddy allocator's alignment was the limit, not the memory (patch 0022). And
a test that passes once proves little here: the change that caused this had passed `ssh-test.sh`
once, and then failed five boots of five. Compare old and new over several boots. (From
`completed/20261228_kernel_without_networking.md`, 2026-12-28.)

### Generic kernel code still has odd-address accesses; the first use of a driver on a 68000 is the test

`slhc.c` (CSLIP) stores a checksum through a `__sum16 *` at whatever address the bytes before it
leave. Every CPU that tolerates it hides it, and here ping worked and the first compressed TCP packet
panicked with an address error. Run the data path a driver is there for, not only its bring-up; then
`addr2line -fe vmlinux.unstripped PC` and `put_unaligned()`. (From
`completed/20261227_slip_networking.md`.)

### Measure a subsystem's size with a driver configured in; dead code elimination drops the rest

With `LD_DEAD_CODE_DATA_ELIMINATION`, enabling fbcon, the fb core and a font without any fbdev
driver grew the kernel by 1 KB: nothing called `register_framebuffer`, so the linker removed all
of it. The real delta was 51 KB once the driver was in. A config-delta measurement needs the
code path that reaches the subsystem, or it measures the linker. (From
`completed/20261203_fbcon_st_console.md`.)

### On no-MMU, a flat binary's text is loaded once from ext2 and shared, but only while a process has it mapped

`binfmt_flat` maps the text with `vm_mmap(file, MAP_PRIVATE)`; `mm/nommu.c`'s `do_mmap_private`
asks the filesystem for a direct mapping and otherwise allocates a power-of-two block
(`alloc_pages_exact`, trimmed to the page count) and reads the file into it. ext2 has no
`mmap_capabilities`, so the first BusyBox process loads the text into a block of its own. Later ones
share it: `do_mmap` looks for a read-only mapping of the same file first (`VM_MAYOVERLAY`), and
`/proc/<pid>/maps` shows the same address in every process. When the last one ends the text is freed,
and the next start needed a free 512 KB block for 268 KB (until patch 0022), which a machine in use doesn't
have: `exit` in the only shell left no way back to one until init kept the text mapped. This entry said "copied
per process" until 2026-12-28, from reading `do_mmap_private` without its caller; compare the
addresses in `maps`. ramfs maps in place, and
`init/initramfs.c` truncates every file to its size before writing so the pages are contiguous
(a file `cp`'d into a ramfs later is not). `flthdr -p` must show no `Load-to-Ram`, which
elf2flt sets when the text has relocations (`-msep-data -Wl,-move-rodata` keep it clean). In
`/proc/<pid>/status` the text shows under `Shared:` either way, so compare `free`, not `Mem:`.
(From the BusyBox item, 2026-12-03.)

### A printk drawn on the screen console while a key arrives loses the key; keep notices off the screen in a session

The console item recorded that any interrupts-off stretch over 1.3 ms can lose an ACIA byte and
that a printk flush to the screen is one. The first time it bit: `random: crng init done` is
fed by the first keystrokes of the session, so it is drawn while the user types, the lost byte
released all keys and a `"` typed with Shift arrived as `'`, and hush waited for the closing
quote. Both inits now set the console log level to 4 (`dmesg -n 4`, `klogctl(8, NULL, 4)`) as
nugget-linux's inittab does; the messages stay in `dmesg`. (From the BusyBox item, 2026-12-03.)

### Measure console drawing on lines fbcon draws live; the boot log is replayed, not drawn

The VT replays the printk buffer into its 80x25 cell buffer at `con_init`, long before the
framebuffer exists, and fbcon draws those rows once when it takes over, so "boot with and
without console=tty0" measures the drawing of a handful of late lines: 9 ms a line, said the
console item. A line written from user space costs 0.34 s at 16 MHz, profiled in the BusyBox
item: fbcon's `SCROLL_MOVE` is `fbcon_redraw_blit`, a cell compare that hands the driver one
`bmove` per run of equal cells (16 scan lines high), a thousand small `memmove`s per scroll
instead of one 30 KB move. (Correction, 2026-12-27: the runs are of *changed* cells; equal cells
are skipped, so near-identical test lines flatter that path: measure with real text. Patches 0015
and 0016 replaced it with one move.) Measure drawing by typing lines and bracketing them with
`/proc/stat` or the profiler, never by the boot time. (From the BusyBox item, 2026-12-03;
`thoughts/20261203_console_output_cost.md` has the profile.)

### /proc/partitions counts 1 KB blocks: an odd sector count shows one sector less than the table

The ACSI installer's table helper computes partition sizes in 512-byte sectors from the AHDI root
sector and compared them with `/proc/partitions`, whose third column is `bdev_nr_sectors() >> 1`:
the FAT partition our image tool writes is 16383 sectors long (it starts at sector 1), the kernel
reported 8191 blocks, the helper saw 16382 against 16383 and refused the first install run as a
table mismatch. Compare in the kernel's unit (`sectors / 2` against blocks), and remember the same
rounding when a partition size from `/proc/partitions` is turned back into sectors. The kernel
also truncates a partition that runs past the device to the device's end and skips one that
starts past it or has size 0 (`block/partitions/core.c`, `blk_add_partition`); a replica of the
table walk must apply the same three rules or it will mismatch on a broken table, which is
exactly when it matters. (From the installer item, 2026-12-04; `userland/acsipart.c`.)

## Emulation

### Hatari autostarts only through its GEMDOS emulation; on a disk image, write the INF yourself

Hatari's `--auto C:\PROG.TTP` serves TOS a virtual desktop INF file, but only when GEMDOS HD
emulation (`--harddrive`) is on. Booting an ACSI image alone (`--acsi 0=img`) sits at the desktop.
Put a real `EMUDESK.INF` (EmuTOS) with `#Z 01 C:\PROG.TTP@` into the image's root instead, which
is what a real machine would do anyway. Program arguments still arrive through the
`hatari-prg-args` breakpoint chain (`b GemdosOpcode = 0x4B && OsCallParam = 0x0`, then `b pc =
text`, write `basepage+0x80`), which works on ACSI as well; TOS caps them at 126 bytes. (From
`completed/20261203_ttp_kernel_loader.md`.)

### Hatari's control socket: fast-forward off while typing, one screenshot directory per run, profile from breakpoints

`hatari-event keydown/keyup/keypress`, `hatari-option`, `hatari-shortcut screenshot` and
`hatari-debug` all work headless over `--control-socket`, but Hatari polls the socket on a host
timer, so at fast-forward the machine time between two events is hundreds of milliseconds
whatever the host sleeps: a held key repeats. Send `hatari-option --fast-forward off` before
typing and `on` after. `--screenshot-dir` must be private to the run, or parallel runs move
each other's `grab*.png`. `hatari-debug <cmd>` enters the debugger and resets the profiler's
buffer without processing it; a `profile save` from the socket or from a `profile off` writes a
header and `[...]` only (Hatari 2.6.1). What works: `profile on` from a breakpoint script, then
`profile cycles N` or `profile addresses` from a later breakpoint script (`b pc = $<System.map
address> :once :file ...`), aggregated per symbol from the log. (From
`completed/20261203_fbcon_st_console.md`.)

### Hatari's stdout is block-buffered into a log file; wait for files, and send scancodes under 10 in hex

With `hatari ... > log 2>&1` the `WARN : PNG screen dump saved to` line arrives when the stdout
buffer flushes, seconds later or with the next unrelated message, while the PNG itself is
complete when `hatari-shortcut screenshot` returns: a driver that waits for the log line
times out on the second screenshot of a session, one that polls the screenshot directory for a
new `grab*.png` with a stable size does not. The kernel's NatFeats lines come through stderr and
are prompt. Separately, `hatari-event keydown 2` presses the *character* "2" (mapped through
the host keyboard), a longer argument is a number parsed with base 0, so `08` is bad octal and
drops the key: send the eight single-digit ST scancodes as `0x02`..`0x09`, the rest in decimal,
and never a bare character. (From the BusyBox item, 2026-12-03; `tools/shell-drive.py`.)
The TOS console captured with `--conout 2` is on that same stdout; `stdbuf -o0 hatari ...`
makes it prompt, which is what a driver waiting for a TOS program's prompt needs. A prompt is
a line without its newline: match the unfinished last line of the log too, or the wait ends
only when the next line arrives. (From the distribution item, 2026-12-04; `tools/floppy-test.sh`.)

### Hatari boots from the medium given last on its command line; put `--disk-a` before `--harddrive`

A floppy image and a GEMDOS drive directory together: Hatari boots from whichever came last,
and the autostart (`--auto`, the virtual desktop INF) belongs to the boot drive. With
`--harddrive DIR --auto 'C:\PROG.TTP' --disk-a IMG` the desktop comes up idle and the program
never starts; with `--disk-a IMG --harddrive DIR --auto ...` it starts and reads the floppy.
A disk inserted at run time (`hatari-option --disk-a NEXT`) is seen by EmuTOS at the next
access, so a TOS program's "insert the next disk" pause works headless. (From the distribution
item, 2026-12-04; `tools/floppy-test.sh`.)

### The desktop's parameter dialog and EmuCON cap a TTP's line well below TOS's 125; a test that writes the basepage never sees it

TOS hands a program up to 125 characters through the basepage, and `tools/hatari-ttp-boot.sh`
checks exactly that. But a person does not type into the basepage: the desktop's "Open
Application" dialog on the Mega STE's TOS stops at about 53 characters, and EmuCON's line editor
at the screen width minus 4 (76 on the mono screen; `cli/cmdedit.c`), so the 79-character boot
line of the installed system could not be entered on the machine at all while every Hatari run
passed. A limit on the user's path, not the program's, needs a test on the user's path or a
number written down next to the program's; here the fix was to move the line into a file
(`LINUX.CFG`) the loader reads when the dialog is left empty. (From the loader config item,
2026-12-27; `loader/linux.c`.)

### BusyBox init without an inittab on a no-MMU root respawns shells on tty2-4 forever

A root whose `/sbin/init` is BusyBox and which has no `/etc/inittab` gets BusyBox's built-in
table: `rcS`, a shell on the console and one each on tty2, tty3 and tty4, log to tty5. On a
no-MMU kernel `askfirst` is `respawn`, so with no such device nodes the three shells exit at
once and are started again, and the screen fills with "process '-/bin/sh' (pid N) exited.
Scheduling for restart." and "can't log to /dev/tty5". It showed the moment a user dropped
`init=/init` from a boot line to make it fit. Point `/sbin/init` at the init the root is built
for, so the kernel's fallback finds it. (From the Mega STE run, 2026-12-27; `tools/mkroot.sh`.)
