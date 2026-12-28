---
type: initiative
priority: Nice to Have
band: later
---

# Research: did the Mega ST memory controller get the relocation/bounds logic?

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |
| Backlog | 2026-12-03 |
| Active  | 2026-12-28 |
| Completed | 2026-12-28 |

## 2026-12-03: Initial thought

The 2011 dadhacker memoir ("How the Atari ST almost had Real Unix",
`<vault_root>/raw/dadhacker-2011-how-the-atari-st-almost-had-real-unix.md`, wiki page
`<vault_root>/wiki/Atari ST Unix (Mega ST MMU).md`) claims that John Horton built a one-gate-delay
relocation and bounds scheme into the **Mega ST** memory controller: for user-mode accesses a
chosen set of address lines is replaced by a latched constant, and a second register (mask or bit
count) faults when the upper N address bits are neither all zeros nor all ones. Supervisor
accesses pass untouched. The author does not know whether it was documented, whether it was
"snuck in", or whether anything ever used it.

This item answers that question from the artifacts rather than the memoir. It is research only;
the Linux-on-ST boot goal (`backlog/20261203_atari_st_nommu_linux.md`) does not depend on it, and
Linux has no base-and-bounds framework that could use the logic even if it exists.

### Where to look

1. **Chip identity.** Compare the memory-controller part numbers across 520/1040 ST, Mega ST,
   STE and Mega STE (ST "MMU" C025912-xx and successors; the STE/Mega STE GSTMCU combines GLUE and
   MMU). A Mega ST-specific revision is the first thing the memoir predicts.
2. **Recovered silicon.** Christian Zietz's ASIC schematics recovered from die photographs
   (chzsoft.de/asic-web; the vault records his GSTMCU recovery in
   `<vault_root>/wiki/Atari ST Hardware Hacking.md`). Any per-access muxing of address lines keyed
   on the 68000 function codes (FC2 = supervisor) would be visible there.
3. **FPGA reimplementations.** Suska (Wolfgang Förster, VHDL, the most literal ST
   reimplementation), MiST / MiSTer Atari ST cores (Till Harbaum's lineage), and any Mega ST
   specific core. A faithful reimplementation that models an undocumented register would have had
   to discover it; a core that does not model it is weaker evidence.
4. **Printed references.** The ATARI Profibuch ST-STE-TT (1991) appendices and register
   quick-reference (vault holds it, see `<vault_root>/wiki/Atari Technical Reference Books.md`);
   Atari's Mega ST hardware documentation; the Dan Hollis / Atari ST hardware register listing.
5. **People.** Christian Zietz, the Suska author, and the exxos forum are the live sources most
   likely to know of an unexplained register or mux in the Mega ST MMU.

### Likely outcomes

- **Not present**: the memoir overstates, or the feature died before tape-out. Record it.
- **Present, undocumented**: document the register addresses, the function-code gating and the
  fault path (which exception vector, bus error or something else) and publish the finding; it is
  a genuine historical result.
- **Present and known under another name**: link it.

## Acceptance criteria

- A finding is written up (in `project/reference/` or as a vault page update) that states, for
  each of the four artifact classes (chip part numbers, recovered ASIC schematics, FPGA cores,
  printed references), whether it shows user-mode address substitution or an upper-bits bounds
  fault in the Mega ST memory controller, with a citation per class.
- The Mega ST memory-controller part number is compared with the 1040 ST and STE/Mega STE parts
  and the result is recorded.
- The open question on `<vault_root>/wiki/Atari ST Unix (Mega ST MMU).md` is updated with a
  verdict of present / absent / undetermined and the evidence behind it.
- If present: register addresses, gating and fault behaviour are documented well enough that a
  test program on a Mega ST or in a cycle-exact emulator could exercise them.

## Out of scope

- Using the logic from Linux. No no-MMU kernel framework exists for it; that would be a separate
  thought if the research says "present".
- Mega STE and later machines, unless the chip comparison in the first criterion shows the same
  silicon.

## 2026-12-28: Activated

Acceptance criteria and out-of-scope list confirmed by the maintainer, unchanged.

## 2026-12-28: Close-out

**Verdict: absent.** The write-up is `project/reference/mega-st-mmu.md`.

Acceptance criteria:

- **Finding per artifact class, with citations:** verified. The table "Evidence by class" covers all four
  classes and adds the board schematics, which carry the verdict: the chip has no function-code inputs.
- **Part numbers compared:** verified. C025912 in the 520ST, 1040STFM and Mega ST 2/4; C300589-001 in the
  STE; C301705-001 in the Mega STE. All from Atari service manuals.
- **Vault page updated with a verdict:** verified. `Atari ST Unix (Mega ST MMU)` says absent, with the
  evidence.
- **If present, registers documented:** doesn't apply, the logic is absent.

Out of scope, both held: no Linux use was explored, and the STE and Mega STE were looked at only for the
part comparison and because the recovered schematics are of the STE's chip.

Not reached: the AtariAge and atari-forum threads (automated access refused), Suska's VHDL source, and a
die-level view of the C025912. None can change the verdict, since the pins rule the function out.

Spawn-outs: none.

## 2026-12-28: Implementation notes

Intervention level: none. No tests: research only, no code changed.
