---
type: code
band: later
gates: [when-evidence]
depends_on: [acsi_host_driver]
summary: |
  Sleep on the MFP GPIP5 interrupt during the ACSI data phase instead of polling, the way
  MagiC's wait_ACSI does, and share the DMA chip with a floppy driver through one lock. Only
  worth it once something else wants the CPU while a transfer runs.
---

# ACSI: interrupt-driven wait and DMA chip sharing

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Seed from the ACSI driver item

`completed/20261203_acsi_host_driver.md` polls MFP GPIP bit 5 for every command byte and for the
data phase; one `acsi_command` costs about 1 ms of a 16 MHz machine and the CPU does nothing else
meanwhile. MagiC's `wait_ACSI` (`kernel/bios/atari/modules/fdc.s` in the GPLv3 sources, read for
the design only) shows the alternative: check GPIP first (the transfer may be done already), arm
MFP channel 7 (I5, falling edge: AER bit 5 clear), sleep the process on the interrupt with a
timeout, and fall back to the busy wait when there is nothing to yield to. One semaphore
(`dma_sem`) plus the TOS `flock` variable covers the FDC and ACSI together, because they are one
chip; Linux's MMU Ataris do the same with `arch/m68k/atari/stdma.c`.

For this kernel: keep polling the command bytes (a 6-byte handshake through the scheduler at
HZ=50 would be slower than the transfer), sleep only in the data phase with `request_irq` on
`IRQ_ATARIST_FDC` for the duration, and turn `acsi_lock` into the shared lock when a floppy
driver appears. Evidence that would promote this: a workload where the CPU is wanted during disk
I/O (a shell with background jobs, networking), or a floppy driver.
