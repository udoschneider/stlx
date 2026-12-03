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
