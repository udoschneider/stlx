---
type: code
band: mvp
depends_on: [acsi_host_driver, tos_installer]
summary: |
  Twice in the first Mega STE session the hard disk stopped booting TOS after Linux had run on it
  (the driver "gone" from C:). Hatari never shows it; the installer's writes are bounded by the
  kernel's table. First suspect: the ACSI driver's write path on real hardware (DMA write
  sequencing or command bytes), landing sectors where the device did not mean them. Diagnostic:
  image the card before and after one Linux run and diff the sectors.
---

# The hard disk became unbootable after Linux ran on it, twice

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-27 |

## 2026-12-27: Two occurrences in one session

The maintainer, first: "Once I install linux the harddisk driver on C: seems to be gone and
doesn't boot from harddisk anymore" (then "may also have been a user error ... don't bother").
Later the same day, after a fresh set with the LINUX.CFG loader, a reboot that panicked
(`thoughts/20261227_reboot_panic_mega_ste.md`) and more time at the shell: "it seems the HD
became unbootable again". Two in a session is a pattern. Nothing like it in any Hatari run.

What "unbootable" means on an ST: TOS boots from the hard disk only if sector 0 of ACSI target
0 sums to 0x1234 and its boot code loads the driver (HDDRIVER, ICD, AHDI) from the first
partition. "The driver on C: seems gone" fits either sector 0 overwritten (then there is no
partition table at all until a driver from floppy reads what is left) or the FAT of C: damaged
(the driver file itself unreadable). Which of the two, the maintainer can tell with the driver
booted from a floppy: are the partitions still listed?

What is known not to do it in Hatari: `tools/install-test.sh` hashes the TOS partition before
and after an unattended install and requires it unchanged (it was, every run). The installer
mounts TOS partitions read-only, formats only an LNX or RAW partition, and since today writes one
file, LINUX.CFG, on request. The ACSI driver refuses I/O past 1 GB rather than wrapping, and the
block layer bounds every write to the partition the kernel's table defines.

What is different on the machine and could write where the device did not mean to:

1. **The ACSI write path on real hardware.** The ST DMA chip wants a particular sequence for a
   write (the direction bit toggled while the sector count is written, the mode register value
   during the command bytes); Hatari's HDC is lenient about these details, a real DMA chip and a
   real target are not. If a command byte of a WRITE goes out wrong, the device writes the data
   at another block address, and address 0 is the easiest one to get by mistake. The ext2 root
   itself still works afterwards only if the *data* went where the kernel also reads it back
   from, which a block-address error would not give, so look for ext2 errors in the shell session
   too.
2. **The kernel's table against the driver's.** HDDRIVER's and ICD's real root sectors are
   exactly what `thoughts/20261204_real_partitioner_tables.md` says is unverified. A partition
   start the kernel computes differently from the TOS driver puts the whole ext2 root over C:.
   Then C: is damaged but sector 0 is intact, and the partitions are still listed.
3. **The reboot path.** `atarist_reset()` runs the `reset` instruction and jumps into TOS; a
   panic there, or a DMA transfer still in flight when TOS's driver initialises, is a write of
   unknown address. The panic and the unbootable disk arrived in the same session.
4. **The installer's LINUX.CFG write** (new today) is a FAT write by Linux onto C:. Suspect only
   for the second occurrence, and only if the FAT, not sector 0, is what broke.

Diagnostic, cheap and decisive, if the medium is a card: on a PC, `dd` the whole card to a file
before one Linux session (install, or a boot and `poweroff`, one thing at a time), and again
after; `cmp -l` the two files, or a small script that lists the changed 512-byte sectors and the
partition each belongs to. Every sector Linux wrote is then on a list with its address: inside
the LNX partition is expected, anything else is the bug, and sector 0 names suspect 1 or 3. In
Hatari the same diff against a copy of the image shows what the *emulated* run writes, for the
comparison. Until this is done, a card with TOS on it should be backed up before each Linux run.

## 2026-12-27: The partitions are still there

The maintainer, minutes later: "partitions are still there though ...". So sector 0 is intact:
the table and the boot code survived, and the boot code did not find or could not load its
driver from C:. What was written is inside the first partition: its FAT, its root directory or
the driver file's clusters. That drops suspect 3's "DMA at reset" form and points at 2 (the
kernel's start of the Linux partition is not the driver's, so the ext2 root was made over C:)
or 1 (a write meant for the Linux partition landed in C:). Two things tell them apart, both
without new code: `/install.log` on the Linux partition holds the table the installer saw, with
each partition's start sector and size, to compare with the partitioner's numbers on the TOS
side; and the Linux root's own health, since under suspect 2 the ext2 is where TOS thinks C: is
and `fsck` on the card from a PC would show both filesystems claiming the same sectors.
Suspect 4 (today's LINUX.CFG write) stays for the second occurrence only.

## 2026-12-27: HDDRIVER's "reinstall" repairs it; the image is offered

The maintainer: booted HDDRIVER from a floppy, "C: was still there incl all data (and
HDDRIVER)", started HDUTIL from C:, chose reinstall in its file menu, rebooted: "Boot from HD
works." And: "Bootflags maybe?"

So the damage was in what that reinstall rewrites and nothing else: HDDRIVER's boot code in the
root sector, its checksum, and the partition flags (bit 7 of the flag byte marks the bootable
partition, which HDDRIVER's boot code uses to find HDDRIVER.SYS). The partition entries' starts,
sizes and ids were intact, C:'s FAT and files were intact. That is a narrow write: into sector 0,
or whatever sectors HDDRIVER keeps between the root sector and the first partition, with the
table bytes left alone or rewritten unchanged. Nothing in the kernel, the driver or the installer
writes sector 0 by design; `acsipart` and the partition parser read it. Suspect 1 (a write of the
Linux partition landing elsewhere) would have to hit exactly that spot twice to fit, which is a
stretch; a *partial* or *flag* change in sector 0 fits a program that rewrites the root sector
deliberately and differently, and the only such programs around are TOS-side.

The maintainer offers the next broken card's image for analysis here: "Next time the hd doesn't
boot anymore I'll give you the HD IMage to check on your own." That makes the diagnostic
concrete: with the image, read sector 0 (the boot code, its 0x1234 word sum, the flag bytes of
the four entries, the ICD entries at 0x156) and HDDRIVER's reserved sectors, and compare with a
working card's; `acsipart` should also learn to print the flag byte so the installer's log shows
the bootable bits as they were before Linux wrote anything.
