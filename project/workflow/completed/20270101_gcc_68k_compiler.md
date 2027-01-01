---
type: code
priority: Nice to Have
---

# GCC with joolzg's 68000 patches: test it, and make the compiler switchable

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2027-01-01 |
| Backlog | 2027-01-01 |
| Active  | 2027-01-01 |
| Completed | 2027-01-01 |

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

## 2027-01-01: Implementation and measurements

**The patches fit.** All 32 apply to our GCC 16.2.0 on top of crosstool-ng's own patches and ours, without a
rejected hunk, and build with uClinux, bFLT and `-msep-data`.

**The switch:** `STLX_CC=gcc68k`, in `tools/cc.sh`, which every build and test script sources. It sets the podman
volume and the output root (`build/gcc68k/`). `tools/toolchain-build.sh` builds either toolchain; for gcc68k it
fetches the pinned commit and checks it against `docker/gcc68k/SHA256SUMS`. The compiler's version line names
the commit, so the kernel banner does too; `COMPILER` and `COMPILER.txt` record it as well. The default
build is unchanged: against v0.1.0 only build dates differ.

**Sizes and memory**

| | stock | gcc68k | |
| --- | --- | --- | --- |
| `VMLINUX.BIN`, text | 1,187,380 | 1,136,428 | -50,952 (4.3%) |
| `NETLINUX.BIN`, text | 1,814,292 | 1,731,056 | -83,236 (4.6%) |
| BusyBox, text | 274,628 | 264,380 | -10,248 (3.7%) |
| `dbclient`, file | 131,560 | 127,148 | -4,412 (3.4%) |
| available at the prompt, `LINUX.TTP` | 1176 KB | 1236 KB | **+60 KB** |
| available at the prompt, `NETLINUX.TTP` | 412 KB | 508 KB | **+96 KB** |
| available with `sl0` up | 788 KB | 868 KB | +80 KB |

**Speed** in the ST's time (`tools/speed-test.sh`, seconds; the stock run repeated within 1%, `grep` at 8 MHz within 3%)

| | 16 MHz stock | gcc68k | | 8 MHz stock | gcc68k | |
| --- | --- | --- | --- | --- | --- | --- |
| uptime when init starts | 8.89 | 8.18 | -8% | 13.18 | 11.87 | -10% |
| 20 programs | 12.59 | 11.40 | -9% | 21.89 | 19.67 | -10% |
| 20 pipelines | 24.46 | 22.25 | -9% | 42.78 | 38.28 | -11% |
| `grep` through 280 KB, twice | 99.57 | 88.58 | -11% | 167.21 | 153.02 | -8% |
| 200 lines on the screen | 18.73 | 17.07 | -9% | 27.36 | 24.70 | -10% |

An ssh login with one command: 47 to 45 s at 16 MHz, 90 to 87 s at 8 MHz. Little changes where the time is in our own assembly: X25519 12.5 to 12.3 s, a signature 23.1 to 22.5 s.

**Tests:** all 16 runs of the suite pass with everything built by gcc68k, and the log search is clean. The
strict-alignment check is clean with both compilers.

**Do GCC's bugs affect our current build? Not that we can show.** Method: a third compiler, stock plus only the
bug fixes that apply without the optimizations (patches 03, 05, 06, 13, 16, 22, 31, 32), and a comparison of every
function's code with the stock build's:

| | functions | changed by the fixes |
| --- | --- | --- |
| kernel with networking | 14,279 | 14 |
| BusyBox | 849 | 2 |
| C library | 1,435 | 1 |
| Dropbear client | 867 | 2 |
| our own programs, `dropbearkey` | | none |

All 19 were read, and none is wrong in the stock build. Most swap operands or registers. `mfp_irq_unmask`,
`__show_mem` and `__skb_flow_dissect` use `bset` with a register on a byte, which is only wrong for bit numbers
above 7, and theirs never are. `__change_pid` and Dropbear's `ed25519_sign` have a loop that is only wrong
above 2^31 rounds. libtommath's `mp_from_ubin` keeps a pointer over a `realloc`, and updates it each time. So v0.1.0
needs no repair. Limit: patches 15, 17 and 23 need the optimizations and could not be checked this way.

**KUnit:** in group 2 the two compilers differ in one suite, `stackinit`: two failures with gcc68k. The test
expects the same stack position in two calls, which GCC does not promise; with `-fno-defer-pop` for that file
both give 99 passed, 0 failed. `kunit_platform_device` fails with both.
Group 1 (trees, bitmaps, division, checksums, crypto) ran to its end with both: 179 ok and the same 2 not ok
(`kunit_platform_device` and its suite), and no other difference in 2,414 log lines.

**The rule of round 2:** the suite passes in Hatari, and memory is over its line (+60 KB, 40 asked). Speed is at
its line: 8 to 11%. Correctness: no bug shown in our build. Open: the run on the Mega STE.

## 2027-01-01: The suite on the package for the Mega STE, and a lost character

The whole suite ran again on the clean build `v0.1.0-3-g2631f53-gcc68k`, the one meant for the Mega STE. 15 of 16
runs passed. `serial-test.sh -L` failed once: getty saw `oot` instead of `root`. Repeated, it passed 4 of 4
with this build and 4 of 4 with stock.

It is not the compiler. Answering getty's prompt at once, again and again within one boot, loses the first character with
both: 30 of 666 tries with stock, 31 of 723 with gcc68k. With 0.1 s before typing: 0 of 454 (gcc68k not tried,
stock only). In a run with 12 lost characters the driver's `rx` count is 12 short and shows no overrun. The driver
reads the data register in one place while receiving, and counts there, so the loss looks to be before the driver, in
Hatari or the pty. That is not proven. v0.1.0 has the same driver. The test is unchanged, so it can fail this way
again, in roughly 1 of 20 runs.

## 2027-01-01: The maintainer's run, in Hatari on a Mac

Two screenshots from Hatari 2.6.1 (Mega STE, 4 MB, EmuTOS 1.4.0), not from the real machine. Both kernels boot,
`/proc/version` names `gcc-68k be36c54`, `/root/test` survives, `free` shows 1216 KB available with `LINUX.TTP` and
496 KB with `NETLINUX.TTP`. The second shows "mounting unchecked fs". With fresh images, `reboot` and `poweroff` leave
ext2 marked clean with both compilers, and the next boot has no such line; so a session before it most likely
ended without either. The run on the real Mega STE is still open.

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

## 2027-01-01: Criteria revision

Maintainer's decision: "an install, a boot and a file check on the Mega STE" moves to
`backlog/20270101_gcc68k_megaste_run.md`, so that this item can close on what Hatari shows.

## 2027-01-01: Close-out

**Decision: keep the patched compiler as an option** (`STLX_CC=gcc68k`). The rule of round 2 is met on memory:
+60 KB available with `LINUX.TTP`, 40 asked. Speed, 8 to 11%, is at its line of 10% and doesn't decide. No bug of our
current build was shown. Releases stay on the stock compiler.

Acceptance criteria:

- **Switchable:** verified. `tools/cc.sh` sets the toolchain and the output root; both `COMPILER` files name their
  compiler; an unknown name stops with exit 2. Both builds booted again today: 1176 and 1232 KB with `LINUX.TTP`, 412
  and 508 KB with `NETLINUX.TTP` (earlier runs of gcc68k showed 1236).
- **Reproducible:** verified. `tools/toolchain-build.sh gcc68k` built it once from the pinned commit; the 32 checksums
  were checked again, the 25-minute build was not repeated.
- **Tested:** verified in Hatari. All 16 runs passed on the first build; on the clean build 15 of 16, and the serial
  login, which lost a character, passed 4 of 4 repeats (it happens with both compilers, see above). KUnit: compared,
  one difference, explained. Strict alignment: clean. The Mega STE part: see the revision.
- **Measured:** verified, tables above.
- **Decided and reported:** verified. The report for joolzg is written and handed to the maintainer, who posts it.

Out of scope, all held: releases unchanged, no `-O2` kernel, nothing for the 68030.

Verification run: `STLX_CC=gcc68k tools/hatari-boot.sh`, exit 0.

Spawn-outs: `backlog/20270101_gcc68k_megaste_run.md`. How to use the compiler: `project/reference/build-and-test.md`
and `docker/README.md`.

## 2027-01-01: Implementation notes

Intervention level: minor. The maintainer ran the image in Hatari and moved the Mega STE check out.
