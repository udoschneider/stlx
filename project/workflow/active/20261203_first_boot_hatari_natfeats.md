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
