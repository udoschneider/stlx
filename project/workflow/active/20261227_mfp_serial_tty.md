---
type: code
priority: Should Have
band: later
---

# MFP USART tty driver

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-27 |
| Backlog | 2026-12-27 |
| Active  | 2026-12-27 |

## 2026-12-27: Initial thought

Split out of the networking spar (`backlog/20261227_slip_networking.md`) on the maintainer's
call: networking runs over SLIP on the MFP serial port, and stlx has no tty driver for that port.
The "MFP serial console" the kernel has today is a write-only early console. Mainline dropped the
Atari MFP and SCC tty drivers long ago, so this one is new code.

**Port: the MFP USART, not the Mega STE SCC.** Maintainer's choice. The MFP is on every ST and
Hatari emulates it. The SCC (Z85C30, 3-byte FIFO, faster) exists only on the Mega STE and TT, and
how complete Hatari's SCC emulation is has not been checked.

**Useful without networking:** a `getty` login on the modem port, a serial console that takes
input, `rz`/`sz` file transfer. It also gets its own acceptance criteria, so a failed latency
measurement blocks networking honestly, instead of leaving one large item half done.

### The core risk: receive overruns behind level-6 handlers

- At 19200 baud a byte arrives every 520 µs (about 8300 cycles at 16 MHz). The USART holds one
  byte.
- Every MFP source interrupts at CPU level 6, and the handler runs at that level, so USART
  receive waits behind any running level-6 handler: IKBD, the Timer C tick (measured about 165k
  cycles before the fast 64-bit helpers), printk flushes to fbcon. A 10 ms stall drops about 19
  bytes at 19200.
- RTS/CTS is wired on the ST (RTS on PSG port A, CTS on MFP GPIP 2), but a USB serial adapter on
  the host keeps sending a few bytes after RTS drops, and one byte of buffer can't absorb them.
- Hatari's RS232 emulation is unlikely to overrun the way real hardware does. A clean Hatari run
  proves the protocol, not the timing, and the timing has to be measured on the Mega STE.
- `project/lessons.md` § "Keep an MFP handler to microseconds" applies directly: the receive
  handler reads the byte into a ring buffer and leaves. tty work is deferred.

### Spawn-out, not in this item: MFPSPD / RSVE / RS-Speed baud mods

The maintainer wants real-hardware support for WRS's MFPSPD
(<https://www.wrsonline.de/mfpspd.html>, manual <https://www.wrsonline.de/pdf/MFPSPD.pdf>,
4th edition 2002). From the manual:

- It plugs onto the 48-pin DIP MC68901, and **MFP pin 16 is lifted from the mainboard**. The
  manual says that is where "the MFP receives the new baud rate". Pin 16 is TDO (Timer D output,
  which feeds the USART TC/RC clock on the ST) by recollection of the pinout, not confirmed
  against a datasheet.
- 110 → 38400, 134 → 57600, 150 → 115200 baud. Other rates are unchanged. Functionally
  compatible with RSVE (Harun Scheutzow) and RS-Speed (Stephan Skrodzki).
- The hardware can't be detected. TOS learns it through a cookie (`RSPDCOOK.PRG` or HSMODEM). For
  Linux this means an explicit command-line switch (e.g. `mfp_serial.rsve=1`, set in `LINUX.CFG`)
  that maps `B38400`/`B57600`/`B115200` onto the Timer D values for 110/134/150.
- The manual's own warning: 115200 is "practically unusable" on a normal 8 MHz ST and needs an
  accelerator (PAK68/3) or a faster mainboard clock. It recommends HSMODEM's faster routines
  because the mod "makes higher demands on the software".
- Open: whether the Mega STE's MFP package and layout take the board at all. The manual is
  written for the DIP part, and its cramped case is the Mega ST.

Not in this item because Hatari doesn't emulate the mod (CI can't test it) and it makes the
overrun problem worse. It becomes its own thought once this driver's receive path has a
measured loss rate at 19200 on the Mega STE.

## References

- `backlog/20261227_slip_networking.md`: the consumer, depends on this item.
- `project/lessons.md` § "An edge-triggered MFP over a level line", § "Keep an MFP handler to
  microseconds".
- `completed/20261203_fbcon_st_console.md`: level-6 printk flush cost, the IKBD handler pattern.
- `backlog/20261203_atari_st_nommu_linux.md`: "Serial on the MFP stays as the debug path".

## 2026-12-27: Domain-canonicality pass (second-pass stance)

Research against primary sources: Linux 2.2.26 `drivers/char/atari_MFPser.c` and
`arch/m68k/atari/ataints.c`, FreeMiNT `sys/xdd/mfp/mfp.c`, the HSMODEM docs, Hatari `src/rs232.c`.

1. **The driver existed: use it as the reference.** `atari_MFPser.c` (Roman Hodek, Juergen
   Orschiedt, GPL) was in 2.2 and is gone from the 2.4 tarballs, reason not found. It settles:
   the modem port is `ttyS0` (FreeMiNT agrees); RTS/DTR on PSG port A bits 3/4, CTS/DCD on GPIP
   2/1; frame errors don't raise RxErr, so the RX handler checks RSR itself; a baud table
   (2.4576 MHz, prescalers {4,10,16,50,64,100,200}) whose real 110/134/150 use a larger prescaler
   so an RSVE speeder doesn't misfire; Scheutzow's speeder detection (sync loopback timed against
   Timer D); error counts in `icount`. Its `m68kserial.c` framework is gone, so it is the
   reference for a `serial_core` driver, not a line-by-line port.
2. **RTS inside the RX handler.** FreeMiNT and HSMODEM drop RTS in the interrupt at a high-water
   mark (FreeMiNT: 4 KB buffers, marks at 1/4 and 3/4, RTS via PSG register 14). Old Linux used
   the deferred tty `throttle`, too slow for a one-byte buffer. The handler follows stlx's keyboard
   FIFO-and-tasklet split (`project/lessons.md` § "Keep an MFP handler to microseconds").
3. **Overruns are an interrupt-priority problem.** Old Linux made the tick and IKBD SLOW and serial
   FAST; HSMODEM's FASTINT moved TOS's Timer C to IPL 5/4. stlx removed its level-5 tick. Spun out
   as `thoughts/20261227_mfp_irq_priority_split.md` (maintainer's choice). This item's criterion 4
   measures the losses without it.
4. **Hatari, confirmed from source:** reads the next host byte only once UDR is read, so no baud
   pacing and no overrun (RSR overrun never set); no RTS/DTR to the host (CTS/DCD come from the host
   via `TIOCMGET`); receive only while Timer D runs; `--rs232-in` must name an existing file, a pty
   works. Hatari proves protocol, not timing or flow control.
5. **MFPSPD spawn-out gets cheaper:** the detection code exists. Whether MFPSPD answers it like
   RSVE (it claims functional compatibility) is unverified.

## 2026-12-27: Promoted to backlog

Maintainer: promote, type code, Should Have. Criteria accepted as drafted. Second pass under the
domain-canonicality stance, above. `slip_networking` depends on this item; the priority split is a
sibling, not a dependency: this item ships and measures without it.

## 2026-12-27: Activated

Moved to `active/` the day it was promoted. The four acceptance criteria and the out-of-scope list
were shown to the maintainer and confirmed unchanged. Order of work: the driver plus the Hatari pty
loopback script (criterion 1), then getty (2), then the error counters (3). The Mega STE
measurement (4) is left for the maintainer at the machine, with the commands and the record format
prepared here. The driver's cost is recorded in KB and as rootinit `MemAvailable`, because it
counts against the SLIP item's 1024 KB floor.

## Acceptance criteria

- [ ] Hatari: a `tools/` script connects Hatari's RS232 to a pty and sends a 64 KB random file
      host→ST and ST→host at 19200 8N1; checksums match both ways.
- [ ] A `getty` on the modem port in Hatari lets you log in from the pty's host side to a working
      BusyBox shell; `stty` reports 19200.
- [ ] Overrun and framing errors are counted and visible through `TIOCGICOUNT` and
      `/proc/tty/driver/…`.
- [ ] The 64 KB transfer runs on the Mega STE at 19200, with RTS/CTS and without; the item records
      the overrun counts and checksum results (passes on recorded numbers, not on a threshold).

## Out of scope

- MFPSPD / RSVE / RS-Speed baud mods (own thought after the Mega STE measurement).
- The Mega STE / TT SCC.
- The driver as kernel console; the write-only early console stays as it is.
- Modem control beyond RTS/CTS.
- Interrupt priority changes (`thoughts/20261227_mfp_irq_priority_split.md`).
