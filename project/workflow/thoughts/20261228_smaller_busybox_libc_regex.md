---
type: code
refinement_state: raw
summary: |
  No BSD, suckless or ELKS userland beats BusyBox by enough to switch: the same 21 tools are within
  2 KB of sbase+ubase, and the BSD shells need fork(). What does pay is inside the C library:
  uClibc-ng without its glibc extras plus OpenBSD's regex takes 18 KB off BusyBox's 268 KB text.
---

# A smaller BusyBox: OpenBSD's regex and a leaner uClibc, not another userland

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-28 |

## 2026-12-28: Initial thought

Maintainer's question: is there something, for example from the BSDs, that is even smaller than
BusyBox? Answered by compiling the candidates with this project's toolchain and flags
(`-Os -m68000 -msep-data`, uClibc-ng without threads). Not sparred yet.

### Other userlands: no

Linked bFLT files with the same 21 tools (cat, ls, cp, mv, rm, ln, chmod, mkdir, rmdir, touch, head,
tail, grep, echo, pwd, uname, sync, dmesg, df, free, uptime), no shell, same C library:

| | File | text |
| --- | --- | --- |
| BusyBox 1.36.1 | 108,288 bytes | 102,352 |
| sbase + ubase as one binary | 106,324 bytes | 100,256 |

- **Two binaries lose:** each brings its own C library text and needs its own contiguous block, and
  hush runs BusyBox applets without an exec (NOFORK, NOEXEC).
- **BSD tools**, own code without libc: `cat` is 1,688 bytes (OpenBSD), 2,130 (NetBSD), 1,607
  (RetroBSD, from 2.11BSD) against 353 in sbase. `ls`, `cp`, `rm`, `chmod` need `fts.h`, which our
  uClibc has switched off, or other porting; they were not measured.
- **ELKS tools** are small but do less: its `grep` has no regular expressions.
- **Toybox** did not build: it needs `wctype.h`, and our uClibc has no wide characters. No size.
- **Shells:** OpenBSD ksh, NetBSD sh, the RetroBSD Bourne shell and ELKS ash call `fork()`, which a
  no-MMU kernel can't provide. The RetroBSD shell is at least 29.5 KB of own code (three files did
  not compile), hush 27.9 KB. ELKS `sash` uses `vfork()` and is about 21 KB, but has no scripting,
  and `/etc/profile` defines functions.

### BusyBox's C library: yes

Of about 273 KB of text, 118 KB is uClibc-ng, and its glibc-derived `regex.o` alone is 32.7 KB.
OpenBSD's `lib/libc/regex` (BSD licence) compiles to 19.9 KB, 16.7 KB of it linked as code.

| BusyBox, all 42 applets unless noted | text | Saved in total |
| --- | --- | --- |
| today | 274,628 | |
| uClibc without custom printf, GNU glob, hex floats, positional args, `TZ_FILE_READ_MANY` | 270,184 | 4.4 KB |
| the same with OpenBSD's regex | 256,304 | 18.3 KB |
| the same without ping, nc, telnet, ifconfig (38 applets) | 240,996 | 33.6 KB |

`SHOW_USAGE` off saves another 1.2 KB, not worth losing the help. Every variant stays in one 32 KB
block per process. The text has to fit one row of free pages, so 18 KB counts there as well as in
`MemAvailable`.

**Recipe:** build uClibc-ng as `tools/uclibc-build.sh` does with those options off, delete `regex.o`
from `libc.a`, add OpenBSD's `regcomp`, `regexec`, `regerror` and `regfree`, and replace
`usr/include/regex.h` with OpenBSD's (`regex_t` differs, so the header and the library must match).
It compiled with `-Dreallocarray(p,n,s)=realloc(p,(n)*(s))`; a real version should supply the function
properly, the macro has no overflow check.

**The trap:** OpenBSD declares `regoff_t` as `off_t`. BusyBox is built with 64-bit file offsets
(`CONFIG_LFS`), the C library's objects are not, so the two disagree about `regmatch_t`. Plain `grep`
works, `grep -o` never returned. `typedef int regoff_t` in the header cures it.

**Tested:** with that fix `tools/shell-test.sh -q -v ext2` passes in Hatari (Mega STE, 16 MHz, ext2
root), including its `grep -E` and `grep -o` steps. Not run: the reboot and 8 MHz runs, the initramfs
root, the installer, networking, a real machine.

### Open

- Keep the network applets in BusyBox? A separate binary would save 15 KB on `LINUX.TTP`, but on
  `NETLINUX.TTP` it loads a second C library where only about 410 KB are available.
- Behaviour differences: OpenBSD's regex has none of the GNU extensions (`\w`, `\+`, `\|` in basic
  expressions; confirmed on the host for `\w`, `\+`, `\|` and `\b`; `\<` works). hush scripts and
  habits that use them would silently stop matching.
- Does dropping positional arguments (`%1$s`) hurt anything, including Dropbear?
- The installer's BusyBox and Dropbear link the same C library and were not measured.

## References

- `project/reference/memory-on-4mb.md` (the contiguous block rule, the C library lever, the checklist).
- `completed/20261204_busybox_userland.md` (why hush and this applet set).
- `thoughts/20261203_exec_and_shell_command_cost.md` (what an exec costs).
- `build/size-research/` on the maintainer's machine, not in git: sources, scripts and variants.
- Sources: <https://git.suckless.org/sbase>, <https://git.suckless.org/ubase>,
  <https://github.com/openbsd/src>, <https://github.com/NetBSD/src>,
  <https://github.com/RetroBSD/retrobsd>, <https://github.com/ghaerr/elks>,
  <https://github.com/landley/toybox>
