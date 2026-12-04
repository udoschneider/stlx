---
type: code
band: v1.0
summary: |
  Starting a BusyBox applet costs 0.74 s at 16 MHz and 2 s at 8 MHz on both root shapes, and
  a hush builtin line 50 ms of user time; neither is the text copy. Profile one exec (vfork,
  binfmt_flat, uClibc start) the way the console output was profiled, then trim.
---

# An exec costs 0.74 s at 16 MHz: profile the flat loader, vfork and uClibc's start

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Seeded from the BusyBox item's measurements

`completed/20261204_busybox_userland.md` bracketed commands with `grep -E "^cpu |ctxt" /proc/stat`
at both ends on the Mega STE at 16 MHz (USER_HZ ticks, 10 ms):

| Command between the brackets | Added over the bare bracket | Of which user time |
| --- | --- | --- |
| `cat /proc/uptime > /dev/null` (one exec, nothing drawn) | 0.74 s | 0.1 s |
| five `echo a > /dev/null` (hush builtins, no fork) | 0.34 s, 70 ms each | |
| `ls -l / > /dev/null` (one exec, eleven `lstat`, output to null) | 1.64 s | 0.56 s |

With `/proc/uptime` around a bare exec: 1.26-1.29 s at 16 MHz and 2.70-2.74 s on the 8 MHz ST
(that pair includes the drawing of one line, 0.34 s / 0.7 s). The initramfs root (text mapped in
place) and the ext2 root (text copied, 233 KB read from the page cache at about 34 cycles a
byte, which would be 0.5 s if it were the cost) measure the same within 30 ms, so **the copy is
not where the 0.74 s goes**; the flat header has 140 relocations, so relocation is not either.
The suspects, to be settled by one profile (`profile on` at `sys_execve`'s entry, `profile
cycles` at the first `sys_write` of the new process, the scripts of the console-output profile
in `build/shell-test/xip/prof/` adapted): `vfork` and its wakeups (60k cycles each, two or
three per exec), `do_mmap_private` of the 64 KB data block and its zeroing, `kernel_read` of the
26 KB data segment, `flush_old_exec` / `exec_mmap` tearing down the shared `mm`, the
`/proc/self/exe` lookup, uClibc's `__uClibc_main` with linuxthreads initialisation, hush's
`run_applet_no_and_exit` and `getopt32`. The 70 ms a builtin `echo` costs in hush (parse, the
redirect's `dup`s, `write`) is user time and points at hush's parser on a 68000 without a cache.

Why it matters: a person at the prompt pays this on every command, before the output is drawn
(`thoughts/20261203_console_output_cost.md`); together with the tick
(`thoughts/20261203_tick_and_wakeup_cost.md`) these three decide whether the 16 MHz Mega STE is
the usability floor or the 8 MHz ST can be one too.

## References

- `completed/20261204_busybox_userland.md` ("Results", the bracket table and the two root shapes).
- Kernel: `fs/binfmt_flat.c` (`load_flat_file`), `mm/nommu.c` (`do_mmap_private`), `fs/exec.c`,
  `kernel/fork.c` (`vfork` is `clone` with `CLONE_VFORK` on no-MMU).
- BusyBox 1.36.1 `shell/hush.c` (`re_execute_shell`, `run_pipe`), uClibc-ng `libc/misc/internals/__uClibc_main.c`.
