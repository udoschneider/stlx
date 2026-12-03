---
type: code
priority: Must Have
band: mvp
---

# First boot: Atari ST platform in the no-MMU tree, banner on the NatFeats console

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |
| Backlog | 2026-12-03 |
| Active  | 2026-12-03 |
| Completed | 2026-12-03 |

## 2026-12-03: Split out of the initiative

First milestone of `backlog/20261203_atari_st_nommu_linux.md`. Proves the idea or kills it: a
kernel built from the mackerel-linux / nugget-linux tree with a new Atari ST platform
configuration runs in Hatari and talks to the host.

Known work, from the domain review:

- Start from the exact mackerel commit nugget pins (`4fa7985a3`, 7.3.5 baseline); record it.
- `CONFIG_ATARI`, `NATFEAT`, `FB_ATARI`, atakbd all depend on MMU via ATARI. Decouple Kconfig and
  `config_atari()` from `setup_mm` the way Mackerel did for its boards; keep atafb / atakeyb /
  ataints as they are where possible.
- Interrupts: generic m68k `local_irq_enable` drops IPL to 0; the Atari needs the level-2 HSYNC
  kept masked (`ALLOWINT ~0x500`, today only under `MACH_ATARI_ONLY`) or it takes a 15 kHz storm.
- RAM layout per `setup_no.c`: `CONFIG_RAMBASE` / `CONFIG_RAMSIZE`, command line via
  `CONFIG_BOOTPARAM` for now (the loader item replaces it with a handoff).
- Early console: the ARAnyM NatFeats console driver (`arch/m68k/emu/nfcon.c`); Hatari implements
  NF_STDERR and the detection's `__ex_table` fixup is fine on a 68000. Its MMU dependency must go
  with the rest.
- Loading: any means that works, including the Hatari debugger's `loadbin` plus a register poke,
  or a throwaway loader; the real loader is its own item.
- Measure: kernel image size, and free memory after init, on the Mega STE 4 MB configuration;
  write both into the initiative's open question.

## 2026-12-03: Promoted to active

Acceptance criteria and out-of-scope list reaffirmed unchanged by the maintainer at activation.
Work starts on the dev server (no graphical console, podman, no m68k toolchain installed yet;
Hatari 2.6.1 with EmuTOS 1.4 verified headless, see the initiative). Plan, in order:
toolchain and a Mackerel kernel build to prove the build path; `atari_st` platform configuration
decoupled from `CONFIG_MMU` with the HSYNC level-2 mask kept, NatFeats console, `CONFIG_RAMBASE`
/ `RAMSIZE` for 4 MB and a `CONFIG_BOOTPARAM` command line; throwaway load into Hatari for the
banner; initramfs `/init` plus the footprint measurement into the initiative's open question;
`tools/hatari-boot.sh` that fails on a missing banner.

## 2026-12-03: First boot reached, measurements

**Result.** In headless Hatari (`--machine megaste --cpuclock 16 --memsize 4 --monitor mono
--natfeats on`) the kernel prints `Linux version 7.3.5-...` on the host through the NatFeats
console, runs `/init` from a built-in initramfs, which prints a line and `/proc/meminfo`, and
powers the emulator off through NatFeats `NF_SHUTDOWN`. Boot to power-off takes between 300 and
500 frames of the 71.4 Hz mono VBL, so 4-7 s of emulated time, about one second of wall clock.
`tools/hatari-boot.sh` exits 0 on that, 1 without the banner (checked with a frame budget of 40
and with 64 KB of zeros as the kernel), 3 on a panic after the banner.

**Base.** `BASE` records `crmaykish/mackerel-linux 4fa7985a3433f5815a558b7a099d6498aa5cef9b`.
That commit, "Linux 7.3.5 baseline", is vanilla 7.3.5: the Mackerel boards live on that
repository's `mackerel` branch, not on the pinned commit. "The way Mackerel's boards are" turned
out to mean a separate `M68000` machine next to the 68328 boards with its own `config_BSP()`,
interrupt dispatch and exception stubs, not a decoupling of `arch/m68k/atari/`. The platform is
`CONFIG_ATARI_ST` in `arch/m68k/68000/atarist/`, three patches in `kernel/patches/` applied by
`tools/fetch-kernel.sh`.

**What moved unchanged from `arch/m68k/atari/`:** nothing yet, by choice. The MFP register map,
the irq numbering (MFP channel n is irq 8+n, as in `asm/atariints.h`) and the Timer C values
follow the MMU code so `ataints.c`/`time.c` knowledge transfers, but `atarihw.h` drags in
bootinfo and kmap and `ataints.c` needs `kernel/ints.c`/`vectors.S`, which are MMU-only. The
open question "how much of atafb / atakeyb / ataints moves unchanged" is answered for ataints
(not as is) and deferred for atafb / atakeyb to the fbcon milestone.

**Three things that cost time, now recorded:**

1. *Debian's `gcc-m68k-linux-gnu` must not compile the kernel.* GCC's `m68k/linux.h` forces
   `STRICT_ALIGNMENT 0`, so `-mstrict-align` is ignored and `"--------"` initialisers become
   `move.l` to odd stack addresses; the first boot died in `pcpu_dump_alloc_info` with an address
   error before the banner. The crosstool-ng uClinux toolchain (gcc 16.2 with nugget-linux's
   one-line `uclinux.h` patch) honours it and calls `memset` instead. `tools/kbuild.sh` uses only
   that toolchain. nugget-linux's kbuild defaults to the Debian compiler; either their kernel is
   built with the patched one in practice or they have been lucky.
2. *The ST reads vectors 0 and 1 from ROM.* `trap_init()` filling the vector table from 0 bus-
   errored right after the banner. Fill from vector 2.
3. *HZ=100 saturates a 16 MHz 68000.* Profiled with Hatari's `profile` (symbols from `nm`): a tick
   cost about 165k cycles (29.5M instructions over 3386 ticks), `__muldi3` alone 16 % of all
   cycles, `memcpy` of the timekeeper 8 %, PELT's `decay_load` 7 %; init never got past
   unpacking the second initramfs entry in 4.7 min of emulated time. Fixed with nugget-linux's
   `arch/m68k/lib` helpers (one `mul_u32_u32` instead of six `__mulsi3` per `__muldi3`, a 68000
   `__div64_32`) and HZ=50, the lowest rate MFP Timer C reaches directly (2.4576 MHz / 200 /
   246 = 49.95 Hz). nugget and Mackerel-08 use HZ=25 by ticking from a slower source; if 8 MHz
   needs that, tick on every other Timer C interrupt.

**Footprint on the Mega STE 4 MB configuration** (`CONFIG_RAMSIZE=0x3F8000`, the top 32 KB left
to the screen; kernel at 0x1000; `atarist_defconfig`: no block layer, no VT, no network, flat
binaries, built-in initramfs of 2 KB):

| Measure | Value |
| --- | --- |
| `vmlinux.bin` (text + data, what the loader copies) | 976,356 bytes (956 KB) |
| `size vmlinux` | text 804,524, data 168,096, bss 27,469 |
| resident after load, with bss | 982 KB |
| of which init sections, freed before `/init` | 64 KB |
| RAM seen by the kernel (`MemTotal`) | 3064 KB of 4064 KB (the rest: vectors + kernel below `_end`, reserved) |
| free before `/init` (`late_initcall_sync`) | 2740 KB |
| free after init (`MemFree` read by `/init`) | 2764 KB |

So the no-MMU kernel with console only leaves about 2.7 MB of 4 MB. fbcon + vt + atafb + font
(estimated 150-250 KB in the initiative) and a block layer + ext2/FAT + ACSI driver come on top,
each taking from those 2.7 MB; written into the initiative's open question.

**Loading path (throwaway, as planned).** Hatari's `--parse` script runs before the CPU is reset
(PC=0, SR=0), so a conditional breakpoint `b VBL > 20 :once :file load.ini` loads `vmlinux.bin`
with `loadbin` at 0x1000 after EmuTOS has booted, sets `r pc=$1000`, `r sr=$2700` and continues.
Low RAM is TOS's at that moment; the kernel masks interrupts first thing and takes over. The
`.TTP` loader replaces this.

**Not in this milestone, noted for the next ones:** `/init` is 1.9 KB of assembly wrapped as bFLT
by `tools/mkbflt.py` (no relocations, pc-relative); BusyBox on uClibc-ng is the next userland
step and the toolchain for it is built (`stlx-xtools` podman volume, 21 min). The tick cost at
HZ=50 was not re-profiled after the fix (Hatari's profiler stopped cooperating once the kernel
powered the emulator off before the end breakpoint); boot time went from "not in 4.7 minutes"
to under 7 seconds.

## 2026-12-03: Close-out

Acceptance criteria walked with a fresh run of `tools/hatari-boot.sh` on commit `3ec8bb3`:

1. Banner on the host via NatFeats in headless Hatari (megaste, 16 MHz, 4 MB, mono): **verified**,
   `Linux version 7.3.5-g22e500d5d7a8-dirty` on stderr.
2. Reaches `init`; `/init` prints a line; kernel image size and free memory after init printed:
   **verified**, `kernel image 956 KB ... free 2740 KB before init`, then `/init` prints
   `MemFree: 2764 kB`.
3. `tools/hatari-boot.sh` exits non-zero without the banner within a fixed frame budget, zero
   otherwise: **verified**, exit 0 on the boot, exit 1 with `-n 40` and with 64 KB of zeros as
   the kernel; exit 3 on a panic after the banner is an addition.
4. Base commit recorded in README or `BASE`: **verified**, `BASE` and README; a fresh
   `tools/fetch-kernel.sh` clone plus `kernel/patches/` reproduces `arch/m68k` identically.

Out of scope, confirmed not drifted into: no `.TTP` loader (Hatari debugger loads the binary), no
VT, framebuffer or input in `atarist_defconfig`, no block layer or storage driver.

**Intervention level: none.** The maintainer answered the activation question and nothing else;
the three detours (Debian gcc alignment, ROM-mapped vectors 0-1, HZ=100 saturation) were found
and fixed from Hatari's log and profiler. Recorded in `project/instrumentation/closeouts.csv`.

**Spawn-outs:**

- `project/lessons.md` § "Compile a 68000 kernel with a uClinux-target gcc" and § "On a 68000 the
  timer tick is the budget" (cross-cutting; the item-specific numbers stay here).
- `thoughts/20261203_hz25_alternate_timer_c_ticks.md`: HZ=25 by ticking on every other Timer C
  interrupt, gated on evidence from the 8 MHz boot.
- The footprint numbers are in the initiative (`backlog/20261203_atari_st_nommu_linux.md`,
  section "First boot measured"). No reference doc: the operational knowledge is in `README.md`,
  `docker/README.md` and the script headers.

## Acceptance criteria

- The kernel reaches `start_kernel` and prints its version banner on the host via the NatFeats
  console, in headless Hatari (`--machine megaste --cpuclock 16 --memsize 4 --monitor mono
  --natfeats on`).
- The kernel reaches the point where `init` would start (an initramfs `/init` that prints a line
  is enough) and prints the kernel image size and free memory after init.
- `tools/hatari-boot.sh` (name free) in the repo runs the headless boot and exits non-zero when
  the banner is not seen within a fixed number of frames; exits zero otherwise.
- The commit of `mackerel-linux` the tree is based on is written in the repo's README or a
  `BASE` file.

## Out of scope

- The `.TTP` loader (own item), fbcon and keyboard (next milestone), ACSI (own item).
