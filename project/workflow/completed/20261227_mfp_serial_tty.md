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
| Completed | 2026-12-27 |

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

- [x] Hatari: a `tools/` script connects Hatari's RS232 to a pty and sends a 64 KB random file
      host→ST and ST→host at 19200 8N1; checksums match both ways.
- [x] A `getty` on the modem port in Hatari lets you log in from the pty's host side to a working
      BusyBox shell; `stty` reports 19200.

Criteria 3 (error counts) and 4 (the Mega STE runs) moved to
`backlog/20261227_mfp_serial_megaste_run.md`; see the criteria revision below.

## Out of scope

- MFPSPD / RSVE / RS-Speed baud mods (own thought after the Mega STE measurement).
- The Mega STE / TT SCC.
- The driver as kernel console; the write-only early console stays as it is.
- Modem control beyond RTS/CTS.
- Interrupt priority changes (`thoughts/20261227_mfp_irq_priority_split.md`).

## 2026-12-27: Step 1, the driver and the Hatari loopback (criterion 1)

**A correction to the initial thought:** there is no write-only MFP serial early console in the
kernel. The early console is NatFeats (`arch/m68k/emu/nfcon.c`); nothing touched UDR before this
item.

**The driver**, kernel patch 0008, `drivers/tty/serial/atarist_mfp.c`: a `serial_core` platform
driver (`atarist-mfp-serial`, registered in `config.c`), `ttyS0` = major 4 minor 64, new port type
`PORT_ATARIST_MFP` (124). From `atari_MFPser.c`: the registers, UCR with ÷16, RTS/DTR on PSG port A
bits 3/4 (low active, select and write under `local_irq_save`), CTS on GPIP 2 with the active edge
re-armed against the level, frame errors read from RSR with every byte, and the baud table with the
larger prescalers for 110/134/150. 2.2's divisor 21 for 1800 baud matches no prescaler (a bug
there); 1800 is ÷4 × 11 = 1745 baud. Rates 50-19200; anything else rounds to the nearest table
entry and is reported back through termios.

The design follows the keyboard's split and the lessons, with flow control decided in the
interrupt as FreeMiNT does:

- RX handler (RxFull and RxErr): bytes with their tty flag into a 1024-entry `u16` ring, counts
  errors, drops RTS at 3/4 with `CRTSCTS`; when the ring is full it masks RX in IMRA and leaves the
  byte in UDR. No wakeups at level 6.
- A softirq (a one-jiffy timer armed by the first byte, or a tasklet from 1/4 full) feeds the tty,
  releases RTS below 1/4, unmasks RX below 1/2 and takes the waiting byte itself, and does the TX
  wakeups (`uart_port_tx` would call `uart_write_wakeup` from the interrupt).
- `UPSTAT_SYNC_FIFO` makes serial_core call our throttle with or without `CRTSCTS`: throttled, the
  softirq stops feeding the tty, so a reader that stops reading ends with RX held, not with lost
  data. The flip buffers are limited to 8 KB (`tty_buffer_set_limit`; the default is 640 KB).
- TX: one byte per TxEmpty interrupt, enabled through IMRA and primed in `start_tx`.
- DCD and DSR read as on, RI not used (out of scope). `tx_empty` reports the transmit buffer: the
  MFP has no "shift register empty" flag while the transmitter is on.

**The bug Hatari found.** The first 64 KB run stalled after 43 KB with the ring full. When the ring
fills on the byte whose interrupt is being served, the MFP has already cleared that request
(automatic EOI), so masking and later unmasking IMRA fires nothing, and Hatari delivers no new
byte until UDR is read. I first blamed Hatari's IMR emulation, but its `mfp.c` keeps masked
requests pending. The fix is the same either way, and it is needed on the real machine too: after
the unmask, the softirq reads RSR and drains a waiting byte itself.

**The test**, `tools/serial-test.sh`: `tools/serial-xfer.py` makes a pty and symlinks its slave
for `--rs232-in` / `--rs232-out`; `userland/sertest.c` is `/init` on an ACSI root, opens `ttyS0`
raw at 19200 8N1, writes `STLX-READY n`, receives n bytes and prints their CRC-32, writes
`STLX-DATA n` and `/RAND.BIN` (a fresh random file per run), then prints `TIOCGICOUNT` before and
after and its line of `/proc/tty/driver/atarist_mfp`, and powers off. The script compares the host's
CRC of what it sent with the ST's, and the host compares what arrived byte for byte. The same two
programs serve the Mega STE run (`serial-xfer.py --device`, `sertest` from the shell).

| Run (`tools/serial-test.sh`) | host→ST | ST→host | errors |
| --- | --- | --- | --- |
| Mega STE 16 MHz, 64 KB, ×4 | match, 5.3 KB/s | match | all 0 |
| the same with `-C` (CRTSCTS on the ST) | match, 6.3 KB/s | match | all 0 |
| ST 8 MHz (`-m st -c 8`) | match, 2.5 KB/s | match | all 0 |

Hatari has no baud pacing, so the host→ST rate is what the CPU manages when bytes come as fast as
it reads them, including sertest's `read` and CRC. That makes it an upper bound on the receive
cost: a 19200 line brings 1.9 KB/s, about three quarters of the 8 MHz ST's capacity measured this
way, and about a third of the 16 MHz Mega STE's. That is an input for the SLIP item, not a
criterion here. Hatari's `-C` run only proves the flag does no harm: Hatari reports CTS on and
passes no RTS to the host.

**Cost**, measured like the earlier items (`tools/acsi-root-test.sh -o "cpu=16 cache=on"`, port
closed):

| | before | with the driver |
| --- | --- | --- |
| `vmlinux.bin` | 1,398,820 | 1,423,532 bytes (**+24.1 KB**, serial_core included) |
| resident with bss | 1408 KB | 1435 KB |
| free before init | 1928 KB | 1904 KB |
| `MemAvailable` in rootinit | 1380 KB | **1352 KB** (−28 KB) |

An open port adds the tty, the n_tty buffers (about 8 KB), a 4 KB transmit fifo and up to 8 KB of
flip buffers. The SLIP floor (1024 KB with NET and `sl0` up) now starts from 1352 KB.

Criterion 1: met in Hatari. Criterion 3 is wired up, with counters through `TIOCGICOUNT` and the
`/proc` line, both printed by sertest; Hatari never raises an error, so the counts are only seen
non-zero on the machine.

## 2026-12-27: Step 2, getty and login (criterion 2)

Maintainer's decisions: a **real login**, not `getty -n -l /bin/sh`, so the kernel gets
`CONFIG_MULTIUSER=y` (BusyBox `login` calls `setgid`/`initgroups`/`setuid`, which are ENOSYS
without it); and the getty runs **only when the kernel line says `getty=ttyS0`**, set in
`LINUX.CFG`, because a getty from the ext2 root is another copy of BusyBox's text and SLIP needs the
port.

- `userland/stlxinit.c`: a fourth terminal entry. With `getty=<tty>` in its environment (the kernel
  hands init the unknown word) it runs `/sbin/getty -L 19200 <tty> vt100` and starts it again
  one second after the session ends. A missing getty gives up with a message instead of
  spinning.
- `userland/busybox.frag`: `GETTY`, `LOGIN`, `STTY`, BusyBox's own crypt (`USE_BB_CRYPT`).
- `tools/mkroot.sh`: `/dev/ttyS0` (4,64) among the nodes; on the ext2 root `/etc/passwd` with
  `root::0:0:root:/root:/bin/sh` (no password) and `/etc/group`; `/bin/sertest` for the run on the
  machine.
- `tools/serial-test.sh -L` with `tools/serial-login.py`: the installed root's shape (`mkroot -e`)
  booted with `getty=ttyS0`; from the pty it waits for `login:`, sends `root`, waits for the
  prompt, runs `stty` (expects `speed 19200 baud`) and `echo ok-$((6*7))` (expects `ok-42`), then
  `poweroff`. Passed: `login[19]: root login on 'ttyS0'`, `speed 19200 baud; line = 0;`, `ok-42`.

**Found on the way:** the shell's prompt is hush's default `/root # `, on the serial line and the
console alike: the `PS1="stlx# "` in `/etc/profile` has no effect. It predates this item (the
console tests never match on the prompt); noted, not fixed.

**Cost of this step:**

| | before | after |
| --- | --- | --- |
| `vmlinux.bin` (MULTIUSER) | 1,423,532 | 1,439,948 bytes (**+16.0 KB**) |
| `MemAvailable` in rootinit | 1352 KB | **1336 KB** (−16 KB) |
| BusyBox bFLT (getty, login, stty, bb crypt) | 276,076 | 299,808 bytes (**+23.7 KB**) |

The BusyBox growth counts once per running BusyBox process on the ext2 root (a shell, its child,
the getty), and `INSTALL.CPI` carries it too (busybox-install.frag builds on busybox.frag).
Since activation the item has cost the kernel +41 KB and rootinit `MemAvailable` 44 KB (1380 →
1336 KB).

Regression, all on the kernel with patches 0008 and 0009: `tools/shell-test.sh` (both root
shapes, 16 and 8 MHz), `tools/acsi-root-test.sh`, `tools/build-all.sh`, `tools/install-test.sh`
(all eleven runs) and `tools/serial-test.sh` passed.

## 2026-12-27: Step 3, the error counters (criterion 3)

Built in step 1: the receive handler counts parity, frame (read from RSR with every byte, since
frame errors raise no receive error interrupt), overrun (the USART's OE; the byte in the register
is kept and a `TTY_OVERRUN` marker follows), break (once per break, on the B flag's rising edge)
and `buf_overrun` (the ring, which cannot overflow by design: it holds the byte in the USART
instead). serial_core serves them through `TIOCGICOUNT` and `/proc/tty/driver/atarist_mfp`
(`fe: pe: brk: oe: bo:`, each field shown once it is non-zero). `sertest` prints both, before and
after a run.

What Hatari can show: the path works end to end, with `TIOCGICOUNT` answering and the `/proc`
line printed with `tx:` and `rx:`. It cannot show a non-zero error count, because its USART never
sets PE, FE, OE or B (`rs232.c`: RSR holds only what the driver wrote, plus BF). The non-zero
counts come from the Mega STE run (criterion 4), where overruns are the expected result at 19200.
Criterion 3 is closed on that run's numbers, not here.

## 2026-12-27: Step 4 prepared, the Mega STE run (criterion 4), for the maintainer

**Set-up**

- The release from `tools/build-all.sh` installed as usual. The root carries `/bin/sertest`.
  `LINUX.CFG` without `getty=`, so the port is free. Record whether `cpu=16 cache=on` is set.
- Cable: a null-modem cable with **RTS/CTS crossed** (a "full handshake" null modem), from the
  Mega STE's modem port (DB25) to a USB serial adapter on a Linux PC. Record the adapter's chip
  (FTDI, PL2303, CH340...): how many bytes it sends after CTS drops differs by chip.
- On the PC, from the stlx checkout: `tools/serial-xfer.py`, and the same BusyBox as on the ST
  for the file the ST sends:

      head -c 65536 build/busybox/busybox > /tmp/b64

**On the ST, once per boot** (at the shell):

    head -c 65536 /bin/busybox > /root/b64

**Run A, no flow control.** Start the PC side first; it waits up to 10 minutes for the ST:

    PC:  python3 tools/serial-xfer.py --device /dev/ttyUSB0 --baud 19200 --expect /tmp/b64
    ST:  sertest -r 65536 -s /root/b64

**Run B, RTS/CTS:**

    PC:  python3 tools/serial-xfer.py --device /dev/ttyUSB0 --baud 19200 --rtscts --expect /tmp/b64
    ST:  sertest -c -r 65536 -s /root/b64

If a direction loses bytes, `sertest` stops waiting after 10 s without a byte (`-t` changes that)
and goes on to send, and `serial-xfer.py` reports a short count after 15 s without a byte.

**What to record**: one row per run, from the ST's screen (`stlx sertest:` lines) and the PC's
`serial-xfer:` lines:

| Run | CPU | Adapter | host→ST received of 65536 | CRC match | ST→host | rx bytes/s | overrun | frame | parity | brk | buf_overrun | cts changes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| A, no flow control | 16 MHz cache on | | | | | | | | | | | |
| B, RTS/CTS | | | | | | | | | | | | |

- "host→ST received" and "CRC match": sertest's `received N of 65536 bytes, crc32 X` against
  serial-xfer's `sending 65536 bytes, crc32 Y`.
- "ST→host": serial-xfer's `received ... : match` or `MISMATCH` (with the first difference).
- The error columns: sertest's `errors during the run:` line; `cts` from its `counters after`
  line (minus `before`).
- Plus the `stlx sertest: proc:` line, which closes criterion 3 when it shows a non-zero
  `oe:` (or other) count.

The criterion passes on recorded numbers, not on a threshold. The numbers decide how urgent
`thoughts/20261227_mfp_irq_priority_split.md` is, and what the SLIP item's real-hardware loss
criterion can expect.

## 2026-12-27: The serial login on macOS (maintainer, in Hatari)

The maintainer ran the getty login on a Mac with no Linux tools involved:

- the release `disk.img` with `getty=ttyS0` on LINUX.CFG's boot line;
- `tools/serial-term.py` started first; it made the link `/tmp/stlx-serial -> /dev/ttys024`;
- Hatari pointed at that link with `--rs232-in` and `--rs232-out`;
- LINUX.TTP double-clicked from EmuTOS.

`atarist login:` came up, root logged in with no password, and the hush prompt `/root # `
appeared. This is the first run of `serial-term.py` on macOS. Its pty and raw-mode code works
there unchanged.

It does not count toward criterion 4, which needs the Mega STE and a real host.

## 2026-12-27: Criteria revision

Criteria 3 and 4 need the Mega STE, a null-modem cable and a host PC. Criterion 3's plumbing is
in place and works in Hatari, but a non-zero count can't occur there (its USART never sets an
error bit). Neither the machine nor a host is at hand now, so at the maintainer's request both
criteria move, word for word, to a new item, `backlog/20261227_mfp_serial_megaste_run.md`,
together with the step 4 runbook. This item closes on what Hatari shows.

**Criterion 3 removed** (now criterion 1 of the new item): "Overrun and framing errors are counted
and visible through `TIOCGICOUNT` and `/proc/tty/driver/…`."

**Criterion 4 removed** (now criterion 2 of the new item): "The 64 KB transfer runs on the Mega
STE at 19200, with RTS/CTS and without; the item records the overrun counts and checksum results
(passes on recorded numbers, not on a threshold)."

## 2026-12-27: Close-out

Fresh runs on the release kernel and root, all passed:

| Criterion | Run | Result |
| --- | --- | --- |
| 1, 64 KB both ways | `tools/serial-test.sh` (Mega STE, 16 MHz, cache on) | host→ST crc32 911d8ac7 on both ends; ST→host crc32 23429f73 on both ends |
| 2, getty login | `tools/serial-test.sh -L` | `login:`, root, `/root # `, `stty` shows `speed 19200 baud`, `ok-42` |
| (boot regression) | `tools/hatari-boot.sh` | boots to init, MemTotal 2604 kB, MemFree 1920 kB |

Also passed: the maintainer's own login on macOS through `tools/serial-term.py`, covering `stty`,
`/proc/tty/driver/atarist_mfp`, the prompt returning after `exit`, and the halt.

**Out of scope, nothing drifted in:**
- The driver has no baud-mod code: 110/134/150 use 2.2's prescalers so a speeder doesn't misfire,
  and nothing maps the higher rates.
- The SCC is not touched.
- The driver registers no console.
- Modem control is RTS/CTS plus DTR held on; DCD and DSR read as on.
- Interrupt priorities are unchanged.

**Tests:** `tools/serial-test.sh` (the transfer, and `-L` for the login). `install-test`,
`floppy-test`, `shell-test` and `acsi-root-test` cover the loader and init changes made along the
way.

**Spawn-outs:**
- `backlog/20261227_mfp_serial_megaste_run.md`: criteria 3 and 4 and the runbook.
  `backlog/20261227_slip_networking.md` now depends on it.
- `project/lessons.md` § "Masking an MFP source loses the request being serviced: after
  unmasking, poll the register": the 43 KB stall.
- `thoughts/20261227_host_tools_linux_macos.md` (written during the item): the host side of
  transfer, login and SLIP on Linux and macOS.

**Cost, as recorded above:**
- Kernel: +24.1 KB for the driver, +16.0 KB for MULTIUSER.
- BusyBox: +23.7 KB for getty, login and stty.
- rootinit `MemAvailable`: 1380 → 1336 KB, still above the SLIP item's 1024 KB floor.

**Intervention: minor.**
- The maintainer added the loader's named config file (LINUX.CFG/INSTALL.CFG) mid-item.
- The maintainer split off the real-hardware criteria to close this item.
- No correction to the work was needed.
