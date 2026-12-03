---
type: code
band: later
gates: [when-evidence]
summary: |
  Switching on the block layer, the Atari partition parser, ext2 and the ACSI driver grew the
  slab from 220 KB to 576 KB at boot, twice the 189 KB the kernel image grew by. Find out which
  caches hold the 356 KB before the fbcon milestone measures its own footprint on top.
---

# The block layer costs 356 KB of slab at boot, not only 189 KB of image

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Measured in the ACSI driver item

`completed/20261203_acsi_host_driver.md` footprint table: first boot `Slab: 220 kB`, with block layer,
Atari partitions, ext2 and the driver `Slab: 576 kB` (read by `rootinit` from `/proc/meminfo`
before its own read test; page cache at that moment 92 KB cached plus 16 KB buffers, so cache is
not where the memory went). Free memory before init fell from 2740 KB to 2204 KB: 188 KB is the
larger image, the rest is this.

Suspects, in the order to check: `CONFIG_SLUB_TINY` keeping a slab per cache for every cache the
block layer and ext2 create (bio slabs per front-pad size, `biovec-max` objects of 3 KB, bdev,
buffer_head, ext2 inode); the mempools `bioset_init` preallocates for `fs_bio_set` and for each
disk's `bio_split` set; worker threads of `kblockd` and friends (task_structs are slab, their 4 KB
stacks are pages). `CONFIG_SLUB_DEBUG` plus `/proc/slabinfo` for one boot would name them. Not
performance work: the initiative's 4 MB question needs the number per subsystem, and this is the
first one that is not image size.
