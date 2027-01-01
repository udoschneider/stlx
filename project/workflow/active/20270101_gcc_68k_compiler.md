---
type: code
priority: Nice to Have
band: later
---

# GCC with joolzg's 68000 patches: test it, and make the compiler switchable

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2027-01-01 |
| Backlog | 2027-01-01 |
| Active  | 2027-01-01 |

## 2027-01-01: Initial thought

### Trigger

joolzg answered the announcement of v0.1.0 on the forum: their compiler makes the kernel 11% smaller at
`-O2` and 4% at `-Os`, and fixes about 70 known 68k bugs of GCC. It is almost certainly
<https://github.com/joolzg/gcc-68k>: GCC 16.2.0 with 32 patches. Its README has the same two figures and
names stlx as a test.

### What the maintainer wants

1. Extensive tests of how well it works.
2. Perhaps a compiler that can be switched.

### What is known (read, not measured by us)

- **Only the 4% counts.** Our kernels are built with `-Os`. joolzg: 1,187,222 to 1,136,292 bytes, 50,930
  less. Ours, the v0.1.0 kernel without networking: 1,187,380 bytes of text.
- **The compiler bugs may count more.** Our toolchain is GCC 16.2 too. The patches fix bugs that give
  wrong programs without a warning, some of them seen on a 68000 at `-Os` (PR 128637). Whether one of them
  hits our code is unknown.
- **joolzg tested the kernel, not the system.** `bench/linux.sh` boots a kernel without networking in
  Hatari and runs the kernel's KUnit tests in a 14 MB configuration. The last Linux run was with patches 01
  to 30; 31 and 32 were not tested with it. User space, the installer, networking and ssh are not covered.
- **Very new:** the repository is from 2026-12-28 and changes several times a day.
- **No licence file** in the repository. As changes to GCC the patches should be GPL-3.0-or-later, but that
  is for joolzg to say.

### A possible shape

Not their compiler as it is: that is `m68k-linux-gnu` without a C library, and our programs need uClinux,
bFLT and `-msep-data`. Instead, build our crosstool-ng toolchain a second time with their patches in
`docker/patches/gcc/16.2.0/`, into a second podman volume. All build scripts mount `stlx-xtools` by name, so
one variable for the volume switches the compiler for everything, with the same tool names. Patches 01 and 02
are for the `m68k-linux` target and probably not needed; our own strict-align patch stays.

Not checked: whether the patches apply on top of crosstool-ng's own and work with `-msep-data` and elf2flt.
joolzg's tests use neither.

### Traps we already know

- Strict alignment: test the new compiler with the `__builtin_memset` example first (lessons).
- libgcc: patches 09 and 24 change it, and `tools/userbuild.sh` forces libgcc's objects together for a
  16-bit branch.
- Timing: `udelay` is only a few loop iterations here, so another compiler can change short hardware waits.
  Hatari is not proof for those; the Mega STE is.

## References

- `project/lessons.md`, the entries on `-mstrict-align`, libgcc's `lb1sf68.S` and `udelay(20)`.
- `project/reference/build-and-test.md` § "Tests", `project/reference/memory-on-4mb.md` § "The levers".
- `docker/README.md`, `docker/build-toolchain.sh` (`CT_LOCAL_PATCH_DIR`).
- `thoughts/20261228_smaller_busybox_libc_regex.md`: the other way to save text.
- joolzg/gcc-68k: `README.md`, `BUGS.md`, `HANDOVER.md`, `bench/linux.sh`, read on 2027-01-01.

## 2027-01-01: Sparring, round 1: option or default

**Decided by the maintainer: an option first.** Releases stay on the current compiler. The patched one can
become the default later, for a pinned version of the patches, after the full test suite and a run on the
Mega STE.

Cost named in the round: two compilers mean every test twice, so the item needs a point where one of them
is dropped.

## 2027-01-01: Sparring, round 2: is it worth a second compiler

**Challenge:** on size alone the case is weak. 50 KB is about 4% more available memory on `LINUX.TTP`, for 32
patches that change daily, a second toolchain and every test twice. An option nobody uses still has to be
kept working.

**Accepted by the maintainer, the rule for keeping it:** the full test suite passes with everything built by
the patched compiler, and at least one of these holds:

- Memory: at least 40 KB more available at the `LINUX.TTP` prompt.
- Speed: boot, starting a command or an ssh login is at least 10% faster.
- Correctness: it fixes a bug that we can show in our current build.

Otherwise the results are written down, the switch is removed and the item is rejected.

**Added by the maintainer:** it recognises the Atari community's effort. Conceded as a reason to test it
properly, to credit joolzg and to report the results back whatever they are. It does not replace the rule:
it is no reason to keep a compiler that fails it.

## 2027-01-01: Promotion answers

Type `code`. Priority **Nice to Have**: stlx boots and works without it. It rises to Must Have if the tests
show that one of the GCC bugs affects our current build, because v0.1.0 would then have it too.

Acceptance criteria accepted by the maintainer as proposed, all five: switchable, reproducible, tested (with
the Mega STE run), measured, decided and reported. They go into the backlog file in full.

## 2027-01-01: Promoted to backlog

Promoted after two rounds of sparring. The second pass under another stance was offered and declined: the cost
was covered in round 2, and the pinned commit and the keep-or-drop rule limit what we carry.

For whoever starts it: the six build scripts that mount `stlx-xtools` also write to fixed directories under
`build/`, and the tests and `tools/mkroot.sh` read from there. So the switch has to cover the output
directories as well as the volume, or the two compilers' programs get mixed. gcc-68k was at commit
`be36c54a40d3c5139282e36b699f4d4cd1df243a` when this was written; choose the commit to pin at the start.

## 2027-01-01: Activated

Activated by the maintainer on the day of the promotion. The criteria and the out-of-scope list had been
accepted in the same session and were unchanged, so they were not asked again. Pinned: gcc-68k commit
`be36c54a40d3c5139282e36b699f4d4cd1df243a`.

## Acceptance criteria

- **Switchable:** one setting picks the compiler for the whole build (kernels, loaders, C library, BusyBox,
  Dropbear, our programs)
  - without the setting, the build uses today's compiler
  - the two never share output directories, and every build records which compiler made it
- **Reproducible:** one documented command builds the patched toolchain, from a pinned gcc-68k commit with
  checksums
- **Tested:** every test in the table of `project/reference/build-and-test.md` § "Tests" passes with
  everything built by the patched compiler, and also:
  - the kernel's KUnit tests, with the results of both compilers compared
  - the strict-alignment check (`__builtin_memset` at an odd offset, `project/lessons.md`)
  - an install, a boot and a file check on the Mega STE
- **Measured:** a table compares both compilers on kernel and program sizes, the memory available at both
  prompts, and the times for boot, starting a command and an ssh login, at 8 and 16 MHz
  - it says whether one of the GCC bugs affects our current build, as far as we can show
- **Decided and reported:** the keep-or-drop rule of round 2 is applied and the result written down, and a
  report that credits joolzg is ready for the maintainer to post

## Out of scope

- Changing the compiler of the releases: a later decision, after this item
- A kernel built with `-O2`: even with the patches it is more than twice the size
- TT and Falcon (68030)
