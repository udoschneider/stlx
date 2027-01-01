---
type: code
priority: Nice to Have
band: later
depends_on: [gcc_68k_compiler]
---

# The build of the patched GCC on the real Mega STE

| Stage   | Date       |
| ------- | ---------- |
| Backlog | 2027-01-01 |

## 2027-01-01: Spun out of the compiler item

At the maintainer's request, the hardware part of the "Tested" criterion moves out of
`completed/20270101_gcc_68k_compiler.md`. It was sparred and accepted there, so there is no new spar. Everything
else passed in Hatari, which can't stand in for the real SD card adapter, bus timing and serial port.

**If it fails** where a stock build works, the decision to keep the compiler is open again.

## 2027-01-01: The runbook

Build: `STLX_CC=gcc68k tools/build-all.sh`. The package is in `build/gcc68k/dist/`, the card image is
`build/gcc68k/release/disk.img`. Writing the image erases the card; installing erases the chosen partition.

1. Install from the zip (`LINUX.TTP` with `INSTALL.CFG`). Writing the image to a card skips the installer.
2. In `LINUX.CFG`, remove the `#` before `cpu=16 cache=on`, and add `getty=ttyS0` for step 6.
3. `LINUX.TTP`: `cat /proc/version` names `gcc-68k`; note `free`.
4. `echo hello > /root/test; sync; reboot`, start again, `cat /root/test`.
5. `NETLINUX.TTP`: note `free`; `poweroff`.
6. Optional, with a null-modem cable: paste `root` at the login prompt as soon as it appears, about 20 times. In Hatari
   the first character is lost in about 4% of the tries, with both compilers. If that never happens here, it points to
   the emulator.

## Acceptance criteria

- An install, a boot and a file check on the Mega STE with everything built by the patched compiler

## Out of scope

- Changing the compiler of the releases
- The serial error counts and 64 KB runs: `backlog/20261227_mfp_serial_megaste_run.md`
