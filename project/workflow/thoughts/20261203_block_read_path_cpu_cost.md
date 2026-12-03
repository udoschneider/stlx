---
type: code
band: later
gates: [when-evidence]
summary: |
  A 1 MB raw read from the ACSI root costs 4.5 s of system time at 8 MHz and 2.6 s at 16 MHz
  although the driver spends 16 ms in it: about 34 CPU cycles per byte in the block and
  page-cache path. Profile it before the fbcon and BusyBox milestones blame the disk.
---

# The block read path costs 34 cycles per byte on the 68000

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Measured in the ACSI driver item

From `completed/20261203_acsi_host_driver.md`: `rootinit` reads 1 MB sequentially from
`/dev/acsi0p2` through the page cache in 4.5 s of emulated time at 8 MHz (226 KB/s) and 2.6 s
on the Mega STE at 16 MHz with its cache on (396 KB/s), and `/proc/stat` shows all of it as
system time, none idle. Hatari's command trace shows 16 ACSI commands (255 + 1
sectors per 128 KB readahead window) and a timed build of the driver puts each at about 0.9 ms,
so the driver accounts for 16 ms. The remaining 4.5 s, 36 M cycles for 1 MB, is `filemap_read`,
`mpage_readahead`, bio and folio handling, and `copy_to_user`, at roughly 34 cycles per byte,
of which a plain `move.l` copy loop needs about 5.

Hatari's profiler (`profile on` / `profile save`, symbols from `nm`, see
`project/lessons.md` § "On a 68000 the timer tick is the budget") on the read would show where.
Suspects: per-folio work in the page cache (the 256 folios of 4 KB), 64-bit `loff_t`
arithmetic through the software helpers, `memcpy` taking the byte path. Evidence that would
promote this: the BusyBox milestone finding program start-up or `cat` of a file disk-bound,
or the fbcon milestone needing the CPU the disk path burns.
