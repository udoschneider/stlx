# The Mega ST "MMU": no relocation, no bounds check

Researched 2026-12-28. The question: did the Mega ST's memory controller get the relocation and
bounds logic described in Landon Dyer's 2011 memoir (dadhacker.com, "How the Atari ST almost had Real
Unix")?

**Verdict: absent.** The Mega ST has the same memory controller part as the 520ST and 1040ST, and that
chip has no input that tells it whether the CPU is in user or supervisor mode. The scheme was real, but
it was specified for another machine, the unreleased "Enhanced ST" (EST).

Nothing here helps Linux: on every ST, STE and Mega ST, user programs see physical addresses.

## Why the chip can't do it

The scheme (Atari's *EST Memory Controller* spec, 11 April 1986) changes address lines A9-A22 on
user-mode accesses only, separately for program and data, and ignores accesses with A23 set. A chip doing
that needs the 68000's function codes (FC0-FC2), or a signal derived from them, and A22 and A23.

The Mega ST's controller, U30 "STMCU", has none of them. Its CPU-side inputs are A1-A21, D0-D7, AS, UDS,
LDS, R/W, and RAM, DEV and DMA from the GLUE. All 68 pins are accounted for, with the same numbers in
the 1985-era ST pinout and in both Mega ST schematics.

The pins rule out the function, not every trace of it: they can't exclude an unused register on the die.

## Evidence by class

| Class | Shows relocation or a bounds fault? | Source |
| --- | --- | --- |
| Chip part numbers | No: the same part as the 520ST and 1040ST | service manuals, table below |
| Board schematics (pins) | No, and the pins rule it out | Mega ST4 schematic C100166 Rev A, sheet 1; Mega 1 schematic C103276 Rev A, sheet 1; *Atari ST Internals* (Abacus), fig. 1.2-2 |
| Recovered ASIC schematics | No, but they cover the STE's chip, not the Mega ST's | ST-4081 "ST MCU / GLUE Combo", chzsoft.de/asic-web, file `ST4081S.PDF` |
| FPGA cores and models | No | `gyurco/gstmcu` 68199b5, `MiSTer-devel/AtariST_MiSTer` 9c66425, `harbaum/MiSTeryNano` d0cd2bf, `emu198x/atari-st-glue-mmu` a6afedc |
| Printed references | No | Mega ST Service Manual, "Memory Controller" in section 2; ATARI Profibuch ST-STE-TT, 1,526 pages, no hit for the EST registers (vault search, 2026-12-03) |

Details worth keeping:

- **The STE's chip does get FC0-FC2 and A23**, because it includes the GLUE, and still has no relocation.
  Its address multiplexer (sheets 23-25, 27 October 1988) selects between DMA, CPU, video, sound and
  refresh addresses, with no relocation latch. Its register decoder (sheet 4) knows only `FF8001` in the
  `FF80xx` block; the EST registers `FF8003`-`FF800F` don't exist.
- **Those multiplexer sheets are signed by John Horton**, the engineer the memoir credits.
- The FPGA models are weak evidence for the Mega ST: the first three derive from the STE schematics, and
  the fourth from documentation and Hatari.

## Part numbers

| Machine | Memory controller | Source |
| --- | --- | --- |
| 520ST | C025912, "IC, CUSTOM MMU", U15 | 520ST/1040ST Field Service Manual C026118-002, parts list dated 8 July 1985 |
| 1040STFM | C025912, "IC MMU, CUSTOM", U15 | same manual, parts list dated 1 May 1986 |
| Mega ST 2/4 | C025912, "IC CUSTOM MMU", U30 | Mega ST Service Manual, parts list |
| STE | C300589-001, "IC STE MCU GLU 144P", U400 | STe Field Service Manual C302481-001 |
| Mega STE | C301705-001, "IMP GLUE CUSTOM TT", U501; the manual's text calls U501 the GSTMCU | Mega STE Service Manual C302016-001 |

Later replacement numbers for the ST part (C100109, C100601, C101601) come from repair sites and
sellers, not from Atari documents. The Mega 1 schematic shows the same pins, so a replacement in that
socket has the same limit.

## Where the scheme belonged

- The 1986 spec calls its system "EST" throughout. The Atari Document Archive files it as "Vaporware".
- Shiraz Shivji, interviewed in ST News volume 2 issue 7 (1987), on the Enhanced ST: "This is a 68000
  machine and is almost ready. [...] Present Mega ST will not be upgradeable to EST specifications, due
  to larger video bus." So the EST was a separate machine, still unreleased once the Mega ST existed.
- Dyer is reported to have tied the idea to the EST himself, in the AtariAge thread "Atari EST
  Prototype". That is from search summaries only; the forum refuses automated access.

The likeliest reading is that the memoir, written 24 years later, put the right scheme in the wrong
machine. That part is inference.

## Not checked

- The die of the C025912 (the forum user ijor has photographed and reverse-engineered it, unpublished
  as full schematics).
- Suska's VHDL: its site offers no source download that could be found.
- Whether an EST controller chip was ever made.
