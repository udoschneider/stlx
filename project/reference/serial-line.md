# The serial line: ttyS0, cables, login, transfers

The modem port as Linux sees it, the ways to connect to it from Hatari and from a PC, and what its
error counts mean. Networking runs over the same port: `project/reference/networking.md`. The driver's
design history is in `completed/20261227_mfp_serial_tty.md`.

## The port

- `/dev/ttyS0` is the USART of the MC68901 MFP: 50 to 19200 baud, RTS/CTS.
- **One user at a time.** Login, networking and transfers each need the whole port.

| Use | Started by | Freed by |
| --- | --- | --- |
| Login | `getty=ttyS0` on the kernel command line | removing the word, reboot |
| Networking | `slipup` | killing `sliphold`, or a reboot |
| Transfer test | `sertest` | it ends by itself |

- DCD and RI are not read: the port always reports a carrier.
- It can't be the kernel's console. MFPSPD, RSVE and other speeders are not supported.
- The Mega STE's and TT's second serial chip (SCC) has no driver.

## Cable

For a real machine: a **null-modem cable with RTS and CTS crossed** ("full handshake"), from the ST's
modem port (DB25) to a serial port or USB adapter on the PC. A cable without the handshake lines works
only with RTS/CTS switched off **on both ends**.

| Program | RTS/CTS on | RTS/CTS off |
| --- | --- | --- |
| `slipup` (ST) | default | `-n` |
| `sertest` (ST) | `-c` | default |
| `slip-host.py`, `serial-xfer.py` (PC) | `--rtscts` | default |

The device on the PC is `/dev/ttyUSB0` or similar on Linux, `/dev/cu.usbserial-...` on macOS
(`ls /dev/cu.*`). On Linux your user usually has to be in the `dialout` group.

## Login over the port

1. Add `getty=ttyS0` to the end of the `root=` line in `LINUX.CFG` (or `NETLINUX.CFG`) on the TOS partition, and boot.
2. Connect at 19200 8N1 and log in as `root`, no password. **Anyone on the other end of the cable is
   root**, so leave the word out when you don't need it.

**In Hatari**, start the terminal first, then Hatari:

```sh
python3 tools/serial-term.py                      # makes /tmp/stlx-serial; Ctrl-] quits
hatari ... --rs232-in /tmp/stlx-serial --rs232-out /tmp/stlx-serial
```

This works on Linux and macOS.

## Transferring and measuring

`tools/serial-xfer.py` on the PC and `sertest` on the ST send a file each way and compare the CRC-32
on both ends. Start the PC side first; it waits up to 10 minutes.

```
PC:  head -c 65536 build/busybox/busybox > /tmp/b64
ST:  head -c 65536 /bin/busybox > /root/b64

PC:  python3 tools/serial-xfer.py --device /dev/ttyUSB0 --baud 19200 --rtscts --expect /tmp/b64
ST:  sertest -c -r 65536 -s /root/b64
```

Without flow control, leave out `--rtscts` and `-c`. The full runbook with its results table is in
`backlog/20261227_mfp_serial_megaste_run.md`.

## Error counts

`cat /proc/tty/driver/atarist_mfp`:

```
0: uart:MFP MMIO:0xfffffa2f irq:20 tx:12180 rx:193001 RTS|CTS|DTR|DSR|CD
```

Errors appear in that line only when they are not zero:

| Field | Meaning | Usual cause |
| --- | --- | --- |
| `oe:` | overrun: a byte arrived before the last one was read | interrupts held off too long |
| `fe:` | framing error | wrong rate, bad cable |
| `pe:` | parity error | wrong settings |
| `brk:` | break | cable pulled, other end reset |
| `bo:` | the driver's ring or the tty buffer was full | nobody reads fast enough, no flow control |

**Why overruns are to be expected on real hardware:** the USART holds one byte, and at 19200 baud
the next arrives 520 µs later. All MFP interrupts share level 6, and the kernel's tick can hold them
off for 4 to 6 ms. RTS/CTS doesn't fully prevent this: the driver drops RTS when its ring is
three quarters full, not when interrupts are late. If the counts are bad, the remedy under discussion is
`thoughts/20261227_mfp_irq_priority_split.md`.

## What Hatari can and can't show

| Hatari shows | Hatari can't show |
| --- | --- |
| the driver's data path and protocol | overruns, framing or parity errors: its USART never reports any |
| login, networking, transfers | the line's speed: bytes aren't paced at the baud rate |
| the RTS/CTS option doing no harm | flow control: it passes no RTS out and always reports CTS on |

It hands over the next byte only after the last one was read, so nothing is ever lost. A clean run
in Hatari is no evidence about a cable.

## How the driver works

Written for an interrupt load where microseconds count
(`project/lessons.md` § "Keep an MFP handler to microseconds"):

- The receive interrupt puts the byte into a ring of 1024 entries, half a second at 19200, and returns.
- A softirq passes the ring to the tty layer in batches.
- With RTS/CTS, RTS drops when the ring is three quarters full and comes back at one quarter.
- With the ring full, the driver masks the receive interrupt and leaves the byte in the USART.
  Whoever unmasks it must check the status register too, or that byte is never seen
  (`project/lessons.md` § "Masking an MFP source loses the request being serviced").

## Testing

```sh
tools/serial-test.sh        # 64 KB each way in Hatari, CRC-32 compared
tools/serial-test.sh -L     # login through getty
```
