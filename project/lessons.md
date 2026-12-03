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

## Kernel

### On a 68000 the timer tick is the budget: profile it before anything else

Linux's tick (timekeeping with its shadow-timekeeper copies, PELT, EEVDF) cost about 165k
cycles on the Atari ST with the generic 64-bit helpers; at HZ=100 a 16 MHz 68000 did nothing but
service its own tick and init never got past the second initramfs entry. The fixes were
nugget-linux's `arch/m68k/lib` helpers (`__muldi3` from one `mul_u32_u32`, a 68000 `__div64_32`)
and the lowest HZ the hardware timer gives (50 here, 25 on nugget and Mackerel). Hatari's
`profile on` / `profile save` with `nm` symbols, aggregated per function, shows this in one run;
inclusive call-graph numbers across interrupts are not trustworthy, use per-address totals.
(From `completed/20261203_first_boot_hatari_natfeats.md`.)
