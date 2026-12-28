# Reference Index

Topic-based reference docs for this project. Each entry summarizes what the doc covers and when to consult it — in enough detail that the agent can rule a doc *out* without opening it, which is the whole reason this index exists.

Maintained by `/prune-lessons`, which promotes clusters of related lessons out of `project/lessons.md` into a synthesized reference doc here and adds its entry in the same pass. **No orphan references:** a doc without an entry is invisible, and an entry without a doc is a dangling pointer.

## Entry format

```markdown
## filename.md

**Topic:** <one-line topic>
**Covers:** <2-3 lines on scope — what's inside, what decisions or patterns are captured>
**Consult when:** <the situation where the agent should reach for it>
```

<!-- Entries go below, alphabetically by filename. -->

## build-and-test.md

**Topic:** Building, testing and releasing stlx.
**Covers:** What the host needs, every build step and its result, the thread-free C library, how to change
the kernel and export patches, adding applets and programs, what each test proves, which tests to run
after which change, running them in parallel, the release files and the Mac package.
**Consult when:** setting up a machine, changing the kernel or userland, choosing tests, or making a
release.

## mega-st-mmu.md

**Topic:** Whether the Mega ST's memory controller can relocate or protect user programs (it can't).
**Covers:** The verdict and its evidence: chip pins, part numbers across ST, Mega ST, STE and Mega STE,
recovered schematics, FPGA cores, manuals, and the unreleased "EST" machine the scheme was specified for.
**Consult when:** someone suggests hardware memory protection on an ST, or a register at `FF8003`-`FF800F`
comes up.

## memory-on-4mb.md

**Topic:** Memory on a 4 MB machine without an MMU.
**Covers:** The two kernels and what each leaves free, the contiguous-block rule and BusyBox's 32 KB limit, the measured budget and the 700 KB
floor, how to measure a change, reading an allocation failure, the user-space and kernel levers and
what each gained, a checklist for new features.
**Consult when:** adding anything to the kernel or to BusyBox, a program fails with "out of memory", a
test fails now and then, or something "can't fit".

## networking.md

**Topic:** IPv4 over CSLIP on the modem port.
**Covers:** Step-by-step setup in Hatari, on a Mac and on a real machine, the addresses, every option of
`slipup` and `slip-host.py`, reading the counters (`overruns` is not an error), troubleshooting by
symptom, how both ends work and why this route was chosen.
**Consult when:** connecting stlx to the internet, debugging `sl0`, or changing `slipup`, `sliphold` or
`slip-host.py`.

## serial-line.md

**Topic:** The modem port ttyS0: cable, login, transfers, errors.
**Covers:** Who can use the port when, null-modem and RTS/CTS settings on both ends, login through getty,
the transfer check, what each error count means, what Hatari can't show, how the driver works.
**Consult when:** connecting a cable, logging in over serial, interpreting `oe:`/`fe:` counts, or
changing the serial driver.

