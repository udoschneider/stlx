---
type: code
priority: Should Have
band: later
depends_on: [mfp_serial_tty]
---

# The MFP serial driver on the Mega STE: error counts and the 64 KB runs

| Stage   | Date       |
| ------- | ---------- |
| Backlog | 2026-12-27 |

## 2026-12-27: Spun out of the MFP tty driver

At the maintainer's request, criteria 3 and 4 move out of `completed/20261227_mfp_serial_tty.md`,
which closes on what Hatari can show: the driver, the 64 KB pty transfer both ways, and the getty
login, the last also run by the maintainer on macOS.

These two criteria need the Mega STE, a null-modem cable and a host PC, and neither is at hand now.
Hatari can't stand in for them:

- Its USART never sets PE, FE, OE or B, so an error count is always zero there.
- It reads the next host byte only once UDR is read, so it never paces or overruns.

The criteria come over word for word. As the parent's step 3 recorded, the first closes on a
non-zero count seen in a Mega STE run. They were sparred and accepted with the parent, so this item
went straight to `backlog/`, with no new spar. The code they test has shipped: the driver
(`drivers/tty/serial/atarist_mfp.c`, kernel patch 0008), `userland/sertest.c` (`/bin/sertest` on
the root) and `tools/serial-xfer.py`.

`completed/20261227_slip_networking.md` depends on this item, because its real-hardware loss
criterion can't expect anything until these numbers exist. The MFPSPD/RSVE spawn-out and the
urgency of `thoughts/20261227_mfp_irq_priority_split.md` also wait on them.

**Why the counts should be non-zero:** at 19200 baud a byte arrives every 520 µs. Every MFP
source interrupts at level 6, so the USART waits behind IKBD, the Timer C tick and printk flushes,
and it holds one byte. Overruns are the expected result. The counters are already exposed:

- `TIOCGICOUNT`;
- `/proc/tty/driver/atarist_mfp`, where `fe: pe: brk: oe: bo:` each appear once non-zero;
- `sertest`, which prints both before and after a run.

## 2026-12-27: The runbook (carried over from the parent's step 4)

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
- Plus the `stlx sertest: proc:` line, which closes criterion 1 when it shows a non-zero
  `oe:` (or other) count.

The criterion passes on recorded numbers, not on a threshold. The numbers decide how urgent
`thoughts/20261227_mfp_irq_priority_split.md` is, and what the SLIP item's real-hardware loss
criterion can expect.

## References

- `completed/20261227_mfp_serial_tty.md`: the driver's design, the receive ring and RTS handling, the
  Hatari tests.
- `completed/20261227_slip_networking.md`: the consumer of the numbers.
- `thoughts/20261227_mfp_irq_priority_split.md`: the remedy if the overrun counts are bad.
- `project/lessons.md` § "Keep an MFP handler to microseconds".

## Acceptance criteria

- [ ] Overrun and framing errors are counted and visible through `TIOCGICOUNT` and
      `/proc/tty/driver/…`.
- [ ] The 64 KB transfer runs on the Mega STE at 19200, with RTS/CTS and without; the item records
      the overrun counts and checksum results (passes on recorded numbers, not on a threshold).
- [ ] Mega STE: `ping -c 100` to a host over a null-modem cable at 19200 runs; the loss rate is
      recorded (passes on recorded numbers, not on a threshold).

## Out of scope

- Fixing the losses: interrupt priorities (`thoughts/20261227_mfp_irq_priority_split.md`), driver
  changes beyond a bug the run exposes.
- MFPSPD / RSVE / RS-Speed baud mods, and rates above 19200.
- The Mega STE / TT SCC.

## 2026-12-27: Run C, SLIP pings, for the networking item's criterion 5

Added so that one hardware session covers both items: criterion 5 of
`completed/20261227_slip_networking.md` is 100 pings over the null-modem cable at 19200, its loss rate
recorded, no threshold. Do runs A and B first: they need the same cable and a free port, and `slipup`
keeps the port until `sliphold` is killed. A release from after this date is needed (`slipup` on the
root). The PC needs libslirp (`apt install libslirp0`).

**Run C, RTS/CTS:**

    PC:  python3 tools/slip-host.py --device /dev/ttyUSB0 --rtscts
    ST:  slipup
    ST:  ping -c 100 10.0.2.2
    ST:  cat /proc/tty/driver/atarist_mfp
    ST:  ifconfig sl0

**Run D, no flow control** (optional; reboot first, so that the counters start at zero):

    PC:  python3 tools/slip-host.py --device /dev/ttyUSB0
    ST:  slipup -n
    ST:  the same three commands

Stop slip-host.py with Ctrl-C after each run; its last line has the `damaged` count.

| Run | CPU | Adapter | pings received of 100 | loss % | rtt min/avg/max ms | ST `oe:` / `fe:` | sl0 RX errors | host packets damaged |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| C, RTS/CTS | 16 MHz cache on | | | | | | | |
| D, no flow control | 16 MHz cache on | | | | | | | |

If nothing comes back at all, run `ping -s 0`: short packets that get through point to overruns, none
at all to the cable or the port.

## 2026-12-27: Criteria revision, the SLIP pings join

Maintainer's decision: criterion 5 of the networking item (`completed/20261227_slip_networking.md`)
moves here word for word as **criterion 3**, so that item can close. Its runbook is runs C and D
above. That item no longer waits for this one.

Reading the results:

- The round trip can't be shorter than about 90 ms at 19200 (86 bytes each way). Hatari showed 49 ms
  on average with a 32 MHz CPU, so its timing says nothing about the real line.
- `overruns` in `ifconfig sl0` counts compressed packets, not losses (`slip.c`). The error numbers are
  `errors` there, `oe:`/`fe:` in `/proc/tty/driver/atarist_mfp` (printed only when non-zero), and
  `damaged` in slip-host.py's last line.
- `tools/slip-host.py --device` has not yet been run on a real serial port. On a Mac the device is
  `/dev/cu.usbserial-...`.

## 2026-12-28: Run C needs NETLINUX.TTP

Releases now carry two kernels (the two-kernels item, `kernel_without_networking`). Run C, the SLIP
pings, needs the one with networking: start `NETLINUX.TTP`, and keep `getty=` out of `NETLINUX.CFG`. Runs A
and B work with either; record which.
