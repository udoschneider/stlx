---
type: code
priority: Must Have
band: mvp
depends_on: [first_boot_hatari_natfeats]
---

# TOS-side `.TTP` kernel loader

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |
| Backlog | 2026-12-03 |
| Active  | 2026-12-03 |
| Completed | 2026-12-03 |

## 2026-12-03: Split out of the initiative

Decision 2 of `backlog/20261203_atari_st_nommu_linux.md`: Linux is started from TOS by a
`.TTP`, so the command line comes for free and every medium TOS can read is a boot medium.

Known work, from the domain review:

- GEMDOS loads the TTP into the TPA just above `_membot`, which overlaps any low kernel link
  address. Copy the kernel through a stub relocated to the top of RAM, like `bootstra.tos` does.
- Before the jump: `Super()`, `move #$2700,sr`, MFP IERA / IERB cleared, DMA idle, VBL and HBL
  off. On the Mega STE: set $FFFF8E21 for 16 MHz and cache per the command line, and settle the
  cache flush question (write-through, DMA not snooped, unverified).
- Handoff follows the no-MMU kernel's conventions (`setup_no.c`), not a `bootinfo` chain: RAM
  size from `phystop` ($42E) and the command line, passed in registers or at a fixed address the
  kernel reads early. The exact ABI is decided here and documented in the repo.
- Kernel file and optional initramfs read via GEMDOS from the directory the TTP lives in.
- Reference: `bootstra.tos` source (linux-m68k atari-bootstrap) for the ST-side mechanics; the
  memory-handoff part does not apply.

## 2026-12-03: Promoted to active

Acceptance criteria and out-of-scope list reaffirmed unchanged by the maintainer at activation.
Starting point is the first boot item (`completed/20261203_first_boot_hatari_natfeats.md`): the
kernel is loaded by the Hatari debugger (`loadbin` at 0x1000, `r pc=$1000`, `r sr=$2700`), takes
its command line from `CONFIG_BOOTPARAM_STRING` and its RAM size from `CONFIG_RAMSIZE`, and
`config_BSP` writes the Mega STE $FFFF8E21 register under `CONFIG_ATARI_ST_MEGASTE`. No TOS
toolchain is installed; the TTP is assembled and linked with the uClinux binutils and given a
hand-written GEMDOS PRG header, the way `tools/mkbflt.py` wraps `/init`.

Plan, in order: (1) handoff ABI documented in `docs/boot-handoff.md`, kernel reads RAM end and
command line from it with `CONFIG_BOOTPARAM` as fallback so `tools/hatari-boot.sh` keeps
working, and the $FFFF8E21 write moves from the kernel to the loader; (2) `LINUX.TTP`: argument
parsing, GEMDOS reads from its own directory, `phystop` check (refuse under 4 MB), `Super()`,
copy stub at the top of RAM, interrupts and DMA off, jump; (3) boot via `--auto` from a
`--harddrive` directory; (4) from an ACSI image's FAT partition; (5) the 8 MHz ST run and the
2 MB refusal; (6) a boot script that fails when the command line does not appear.

## 2026-12-03: Loader, handoff and boot checks done

**Result.** `LINUX.TTP` (`loader/`, 3.2 KB) started from the EmuTOS desktop in headless Hatari
boots the first-boot kernel through the handoff defined in `docs/boot-handoff.md` and the kernel
prints the command line it was given. Verified with `tools/hatari-ttp-boot.sh` on commit
`1c6bfa1`:

| Run | Command | Result |
| --- | --- | --- |
| GEMDOS drive, Mega STE 16 MHz 4 MB | `tools/hatari-ttp-boot.sh` | banner, `Kernel command line: console=nfcon debug=nfcon`, `/init`, power-off; exit 0 |
| same with an external initramfs | `-i build/kbuild-st/usr/initramfs_data.cpio` | `initrd 0x3f6000-0x3f6a00`, `Unpacking initramfs...`, `Freeing initrd memory: 4K`; exit 0 |
| ACSI image, FAT partition | `-A` | same banner and line, files read by EmuTOS's own ACSI driver; exit 0 |
| stock ST 8 MHz 4 MB | `-m st -c 8` | boots, `machine $0000`, 4096 KB; exit 0 |
| 2 MB | `-r 2 -x "needs 4096 KB of RAM, this machine has 2048 KB"` | loader refuses with that line, no kernel; exit 0 |
| failure paths | `-n 40`; `-x` on a booting run; 130-character line; `-o bogus=1` | exits 1, 5, 2, 5 |
| loadbin path | `tools/hatari-boot.sh` | still boots: `no loader handoff: RAM end 0x3f8000 ...` |

The kernel reports `RAM end 0x400000 (4096 KB)` from `phystop` on both 4 MB configurations and
reserves the 32 KB screen, so `MemTotal` stays 3064 KB as before.

**Handoff ABI** (`docs/boot-handoff.md`, kernel patch 0004): `d0 = "STLX"`, `a0` points at an
eight-long block (magic, version, `phystop`, screen base, command line pointer, initrd start and
end, `_MCH` cookie) placed in the last page under the screen. `head.S` takes `_ramend` from it
before anything runs; `config_BSP` copies the command line, reserves screen and initrd. Without
the magic (Hatari `loadbin`) `CONFIG_RAMSIZE` and `CONFIG_BOOTPARAM` apply, and `setup_no.c` now
treats `CONFIG_BOOTPARAM` as the fallback for an empty line instead of overwriting the BSP's.
`CONFIG_ATARI_ST_MEGASTE` is gone: the loader's `cpu=8|16` and `cache=on|off` set $FFFF8E21,
only when `_MCH` says Mega STE; the default leaves the register as TOS set it.

**Loader mechanics.** Options `kernel= initrd= addr= cpu= cache=` before `--`, kernel line after
it, verbatim; files opened relative to the current directory, which TOS sets to the program's.
`Super(0)`, `phystop` check, both files read into the TPA after the loader's bss, then a stub
copied to the last whole page below `p_hitpa` copies the kernel down to 0x1000 (ascending) and
the initrd up to a page-aligned slot under the stub page (descending; both files fitting in the
TPA guarantees destination >= source), after `move #$2700,sr`, MFP IERA/IERB/IPRA/IPRB/ISRA/ISRB
cleared and the DMA R/W toggle reset ($190/$90 to $FFFF8606).

**Three things worth knowing, found on the way:**

1. *No TOS toolchain needed.* The uClinux gcc with `-mpcrel` emits only `R_68K_PC16` relocations,
   so the TTP linked flat at 0 (`loader/ttp.ld`) runs anywhere TOS loads it and `tools/mkprg.py`
   only prepends the 28-byte GEMDOS header with an empty relocation table (written explicitly,
   as some TOS versions ignore ABSFLAG). `tools/ttpbuild.sh` fails on any `R_68K_32` left, which
   a pointer in initialised data or a program past 32 KB would produce. The gcc driver must not
   link (it goes through elf2flt); `ld.real` with libgcc does.
2. *Hatari's `--auto` needs its GEMDOS HD emulation.* From an ACSI image alone the virtual INF is
   never served; EmuTOS reads a real `EMUDESK.INF` with `#Z 01 C:\LINUX.TTP@` from the partition
   instead, which is also what a real machine would do. `atari-hd-image` plus mtools makes the
   image on the host; the loader arguments still come from the `hatari-prg-args` breakpoint chain
   writing the basepage, which works on ACSI as well.
3. *Partial initrd pages.* The generic `free_initrd_mem` frees only whole pages strictly inside
   `[start, end)`, so a 2.5 KB cpio kept its page. The ST version frees from `start` rounded down
   to `end` rounded up; the ABI therefore requires the loader to give the initrd its own pages.

**Not settled here:** the Mega STE cache flush / DMA snooping question stays with the initiative's
open question for the real-hardware run; the loader resets the DMA chip and the kernel never ran
with the cache on under TOS's data in a way a flush could matter, but nothing was measured.

**Spawn-outs** (thoughts, so they surface in `_MAP.md`):

- `thoughts/20261203_screen_marker_on_real_hardware.md`: a visible kernel-side marker in the
  reserved screen page, because the kernel is silent on real hardware; kept out of this item as
  "anything the kernel does after the jump".
- `thoughts/20261203_loader_cmdline_beyond_basepage.md`: `@FILE` or the ARGV protocol when the
  command line outgrows the 125-character basepage.

Commits: `5ddd748` kernel handoff + ABI document, `f3384d6` loader, `1c6bfa1` boot script and
README.

## 2026-12-03: Close-out

Acceptance criteria walked with a fresh run of every check on commit `80a676d`
(`tools/hatari-ttp-boot.sh` with the options named; all exit 0):

1. `LINUX.TTP kernel=<file> [initrd=<file>] -- <cmdline>` from the EmuTOS desktop via `--auto`
   boots the first-boot kernel to the banner and `/init`, with the given line in
   `Kernel command line:`: **verified**, default run and `-i build/kbuild-st/usr/initramfs_data.cpio`.
2. The same from a GEMDOS drive and from an ACSI image's FAT partition: **verified**, default
   run (`--harddrive`) and `-A` (image from `atari-hd-image`, autostart through `EMUDESK.INF`).
3. RAM size matches `phystop`, 4 MB on the Mega STE and on the 8 MHz ST, 2 MB refused with a
   message: **verified**, `RAM end 0x400000 (4096 KB)` on both (`-m st -c 8` for the ST),
   `-r 2 -x "needs 4096 KB of RAM, this machine has 2048 KB"` for the refusal.
4. The handoff ABI documented in one page: **verified**, `docs/boot-handoff.md`.

Out of scope, confirmed not drifted into: no boot without TOS, no partition boot sector, nothing
added to what the kernel does after the jump (the screen marker went to a thought). The no-loader
path `tools/hatari-boot.sh` still exits 0.

**Intervention level: none.** The maintainer answered the two activation questions and approved
the close-out; the three detours (the gcc driver linking through elf2flt, Hatari's `--auto`
needing GEMDOS emulation, the unfreed initrd page) were found and fixed from the build and boot
logs. Recorded in `project/instrumentation/closeouts.csv`.

**Spawn-outs:**

- `project/lessons.md` § "A TOS program needs no TOS toolchain" and § "Hatari autostarts only
  through its GEMDOS emulation" (cross-cutting; the item-specific detail stays here).
- `thoughts/20261203_screen_marker_on_real_hardware.md` and
  `thoughts/20261203_loader_cmdline_beyond_basepage.md`, written with the results section above.
- The initiative (`backlog/20261203_atari_st_nommu_linux.md`) gets a dated section marking its
  loader open question resolved and pointing at `docs/boot-handoff.md`, which is the operational
  reference; no `project/reference/` doc.

## Acceptance criteria

- `LINUX.TTP kernel=<file> [initrd=<file>] -- <kernel command line>` started from the EmuTOS
  desktop in headless Hatari (`--auto`) boots the kernel from the first boot item to the same
  banner and `/init` line, with the given command line visible in the kernel's `Kernel command
  line:` output.
- The same works from a GEMDOS drive (`--harddrive`) and from an ACSI image's FAT partition.
- RAM size reported by the kernel matches `phystop`: 4 MB on the Mega STE configuration, 4 MB on
  the 8 MHz ST configuration, and a 2 MB configuration is refused by the loader with a message.
- The handoff ABI is documented in the repo in one page.

## Out of scope

- Booting without TOS. Partition boot sectors. Anything the kernel does after the jump.
