---
type: code
priority: Should Have
band: v1.0
---

# Two kernels: with and without networking

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-28 |
| Backlog | 2026-12-28 |
| Active  | 2026-12-28 |
| Completed | 2026-12-28 |

## 2026-12-28: Initial thought

The maintainer's idea: always build *two* kernels, one with and one without networking, and two
config files, so that the same system can be started with or without it. The purpose: run bigger
programs, or several at once, such as MicroEMACS or some dev tools.

**This reopens a decision.** `completed/20261227_slip_networking.md` § "Memory: default kernel, with a
floor" put networking into the one default kernel, not a second image, with a floor of 1024 KB
`MemAvailable` and a separate image as one of the ways out if that was missed. It was: the figure
is 784 KB with `sl0` up (`tools/slip-test.sh`, 2026-12-28), the floor now 700 KB.

**Measured** in Hatari, Mega STE 4 MB at 16 MHz, release `fe981dd`, the same ext2 root for both. The
second kernel is the same source with `# CONFIG_NET is not set` and nothing else changed.

| | With networking | Without |
| --- | --- | --- |
| `vmlinux.bin` | 2,115,780 bytes | 1,430,628 bytes |
| the same, gzip -9 | 1,091,117 bytes | 720,068 bytes |
| `MemAvailable`, one shell, `free` running | 396 KB | 1152 KB |
| largest free block | 256 KB | 1 MB |
| uptime at init | 8.56 s | 6.99 s |

The root needs no change to boot without networking. `slipup` then fails with "the SLIP line
discipline: failed, Invalid argument", which doesn't say why.

**What the block size means.** A program's text needs one contiguous block, so that row decides which
programs start at all. Estimates, nothing built or measured: MicroEMACS probably fits the kernel
with networking; small interpreters fit either; an assembler and linker or a small C compiler are
where 1 MB could decide it; GCC fits neither.

## 2026-12-28: Sparring, stopped early

One Socratic round (what for: the purpose above) and one challenge. The maintainer ended it there and
keeps this as a thought. **Not a completed spar:** the rounds the README asks for before promotion are
still to do.

Objections raised, not answered:

- The second kernel is for programs stlx doesn't have yet. If the first ones fit 256 KB it buys
  little; if they need more than 1 MB it doesn't help. It pays between those sizes.
- Always building two means testing two. A kernel nobody tests breaks unnoticed.
- The floppy set probably grows from three disks to four: disk 3 has 478 KB free, and the second
  kernel takes about 700 KB compressed.
- The loader reads only `LINUX.CFG` by itself. Another file's name has to be typed into the dialog on
  every boot; `thoughts/20261227_loader_tui.md` would make it a menu.
- The installer corrects the partition only in `LINUX.CFG` (`userland/install.sh`). A second config file
  could name the wrong one.

In its favour beyond the purpose: a faster start, and room for shells on all three terminals.

Open questions:

- Which program first, and is it for building on the ST or for scripting? Building that one and
  measuring it would show whether the second kernel is needed.
- Which kernel does `LINUX.CFG` start, and which one does the installer boot?
- Which tests run on both kernels?
- Does this also settle the 2 MB machine question (`project/reference/networking.md` § "Open")?

## 2026-12-28: The maintainer's shape: two loaders, each with its own defaults

- `NETLINUX.TTP` reads `NETLINUX.CFG` and loads `NETLINUX.BIN` by default.
- `LINUX.TTP` reads `LINUX.CFG` and loads `VMLINUX.BIN` by default.

What the code says about it:

- **It answers the objection about typing a file name on every boot**: a double-click picks the kernel,
  and `thoughts/20261227_loader_tui.md` isn't needed for it.
- **Two builds of one source.** TOS doesn't tell a program its own name, so a renamed copy won't do;
  `CFG_NAME` in `loader/linux.c` becomes a build option. 4,344 bytes each.
- **A default kernel is new.** Today `kernel=` is required; it would become optional.
- **`LINUX.TTP` changes meaning:** today it starts the kernel with networking. Whoever updates and
  goes on using it finds `slipup` and `ssh` failing, so those have to name `NETLINUX.TTP`.
- **The installer** corrects `root=` only in `LINUX.CFG`; it has to do both files, or `NETLINUX.CFG` can
  boot the wrong partition. It would itself run on `VMLINUX.BIN`, the smaller kernel, which gives the
  tightest boot more memory.
- **Floppies:** about 720 KB more compressed, so four disks instead of three.

**Decided by the maintainer:** a fourth floppy is fine; both kernels are in the floppy set.

**Proposed, not confirmed:** `slipup` and `ssh` name `NETLINUX.TTP` when the kernel has no networking;
the installer corrects both config files and runs on `VMLINUX.BIN`; shell and installer tests on the small
kernel, SLIP and ssh on the networking one, a boot and shell check on both.

**Decided by the maintainer:** done is defined by free memory, not by a real program. Proposed numbers:
at least 1,100 KB `MemAvailable` at the prompt and a free 1 MB block on the small kernel, with a test that
fails below that.

## 2026-12-28: Promoted to backlog and activated

The maintainer: code, Should Have, implement at once. That also confirms the proposals above. No second
stance was run. The criteria below were written from the scope the maintainer approved.

## Acceptance criteria

- `tools/build-all.sh` makes both kernels from one source, differing only in `CONFIG_NET`, and puts
  `LINUX.TTP`, `VMLINUX.BIN`, `LINUX.CFG`, `NETLINUX.TTP`, `NETLINUX.BIN` and `NETLINUX.CFG` into the zip, the
  floppy set and `disk.img`; `tools/floppy-test.sh` passes on the set.
- From the release's `disk.img`, each loader started with an empty parameter line boots its own kernel to
  the shell.
- On the small kernel at least 1,100 KB are available at the prompt and a block of 1 MB is free; a test
  fails below that.
- The installer runs on `VMLINUX.BIN` and corrects `root=` in both config files, every other byte
  unchanged.
- Without networking `slipup` and `ssh` name `NETLINUX.TTP`; with it `tools/slip-test.sh` (floor 700 KB)
  and `tools/ssh-test.sh` pass.

## Out of scope

- A menu in the loader: `thoughts/20261227_loader_tui.md`.
- Porting a program that needs the room, and `loadinit`.
- Machines with 2 MB.

## 2026-12-28: What the tests found

The first full round failed in `tools/ssh-test.sh`: no block for ssh's 124 KB of text. Counted over boots
up to the first ssh after ssh-keygen: 15 of 15 worked with the init before `4ecaadd` (which holds BusyBox's
text, for the `exit` bug), 0 of 5 with it. A page map at the failure showed 236 KB free in a row across a
128 KB boundary. Kernel patch 0022 takes such a row; 5 of 5 then worked, and again 5 of 5 with the final
build. Tried and dropped: loading the text later in init, writing dirty pages out and retrying in `ssh`,
`drop_slab()` in the kernel.

## 2026-12-28: Close-out

Commits `8cb25fa` (patch 0022) and `b2d30c9`. All runs in Hatari; no run on a real machine.

- Both kernels and all files in the zip, the floppy set and `disk.img`: **verified**, the build of
  `b2d30c9`, four disks, `tools/floppy-test.sh` found every file identical.
- Each loader with an empty parameter line boots its own kernel: **verified**, `tools/release-test.sh`.
- At least 1,100 KB and a free 1 MB block: **verified**, 1172 KB and one block; with `-f 2000` the test
  fails with exit status 4, as it should.
- The installer on `VMLINUX.BIN` corrects both files: **verified**, `tools/install-test.sh`, run `folder`,
  compared byte for byte.
- The messages, and networking on the other kernel: **verified**, `release-test.sh`; `slip-test.sh` with
  788 KB; `ssh-test.sh` twice in a row.

Out of scope stayed out. Intervention: none. Spawned: a note in
`backlog/20261227_mfp_serial_megaste_run.md` that its pings need `NETLINUX.TTP`; a lesson on page maps.
With patch 0022 init may no longer need to hold BusyBox's text, which would give `exec PROGRAM` about
300 KB back; not tested.

## References

- `completed/20261227_slip_networking.md`: the decision this reopens, and where the memory goes.
- `thoughts/20261227_loader_tui.md`: choosing an entry at boot.
- `project/reference/memory-on-4mb.md`: why the contiguous block decides.
- `project/reference/ssh.md` § "Memory": a program that already hit the block limit.
