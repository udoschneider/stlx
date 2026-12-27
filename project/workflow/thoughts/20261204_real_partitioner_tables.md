---
type: code
band: v1.0
summary: |
  The installer's AHDI walk is verified against tables our own tool writes (primaries, one XGM
  chain); HDDRIVER's and ICD's real tables, a TOS partition's BPB and media byte, and CHZPart in
  Hatari are not. Collect them at the Mega STE run and turn each into a fixture for acsipart.
---

# Real partitioner tables for the installer's table walk

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-04 |

## 2026-12-04: Seeded at the installer item's close-out

`completed/20261204_tos_installer.md` ships `userland/acsipart.c`, a user-space copy of
`block/partitions/atari.c`'s walk (primaries, XGM chains, the ICD fallback), cross-checked at run
time against `/proc/partitions`. What `tools/install-test.sh` exercises is the table
`tools/mkacsi-image.sh` writes: two primaries, and with `-X` one XGM chain of two sub-partitions.
Named as untested there:

- **ICD-format tables** (entries at 0x156, read only when there is no XGM chain and the first
  ICD id is accepted): no fixture, no run.
- **HDDRIVER's and CHZPart's XGM chains** on a real disk: the chain our tool writes follows
  `atari.c`'s reading of the layout (sub-root sector per partition, link relative to the region),
  not a captured table.
- **A real TOS partition's BPB**: Linux reads a GEM/BGM partition as FAT12 when it has 4084
  clusters or fewer and rejects media bytes outside 0xF0 / 0xF8-0xFF; Hatari's `mkdosfs -A`
  partition is the one tested case. The README says "8 MB or more".

The run-time cross-check catches a disagreement before anything is written (the installer
refuses), so this is about coverage, not safety. The cheap move: at the Mega STE acceptance run
(the initiative's), `dd` the root sector and each sub-root sector of the real disk (and of a card
partitioned by CHZPart and by HDDRIVER, if at hand) into `project/reference/` or a test fixture
directory, and give `acsipart` a host-side mode or a small harness that walks a root-sector file
against a recorded `/proc/partitions`, so every captured table becomes a regression case.

## 2026-12-27: One more thing for the Mega STE run

`completed/20261227_loader_cmdline_beyond_basepage.md` lets the installer write one file,
`LINUX.CFG`, onto the TOS partition through Linux's msdos filesystem. In Hatari that partition
is one our own tool formatted. On the Mega STE: does TOS, with HDDRIVER's or ICD's FAT, read
the file back as written, and does the desktop still show the folder intact? Check it after the
first install there, next to the table fixtures.
