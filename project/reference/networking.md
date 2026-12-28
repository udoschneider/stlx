# Networking: IPv4 over CSLIP on the modem port

How stlx gets onto the internet, how to set it up in Hatari and on a real machine, how the pieces
work, and what to check when it doesn't. The design history and the measurements behind it are in
`completed/20261227_slip_networking.md`.

## Overview

```
 ST (Linux)                                      PC or Mac
 ping, nc, telnet
 TCP/IP stack
 sl0: SLIP line discipline + VJ compression
 ttyS0 (atarist_mfp) ── serial line ───────────── tools/slip-host.py
                        null-modem cable, or      SLIP framing, VJ compression, ARP
                        Hatari's RS232 on a pty   libslirp: NAT, TCP, DNS
                                                  ordinary sockets ── the internet
```

- **stlx is a client only.** `ping`, `nc`, `telnet` and `ssh` (`project/reference/ssh.md`) go out. Nothing listens: no telnetd, no inetd,
  no ptys, no `nc -l`.
- **The PC side needs no root** and no SLIP support in its kernel. It is one Python program plus
  the libslirp library, the same on Linux and macOS.
- **IPv4 only.** No IPv6, Ethernet, PPP, packet sockets, unix sockets or netfilter in the kernel.

| Address | What it is |
| --- | --- |
| 10.0.2.15 | the ST (`sl0`) |
| 10.0.2.2 | the gateway; answers ping. A TCP connection to it reaches **the PC's own 127.0.0.1** |
| 10.0.2.3 | the name server, forwarding to the PC's; preset in the root's `/etc/resolv.conf` |

The second line means that programs on the ST can reach every service that listens on the PC's
loopback address, including ones meant to be private to the PC. That is libslirp's normal
behaviour, handy for tests.

## Setup on the PC or Mac

Install libslirp and have Python 3:

| System | Command |
| --- | --- |
| Debian, Ubuntu | `sudo apt install libslirp0` |
| macOS | `brew install libslirp` |

On Apple silicon, Python and libslirp must have the same architecture. If the library isn't found,
name it: `--lib "$(brew --prefix libslirp)/lib/libslirp.dylib"`.

## Walkthrough 1: Hatari

Needed: `build/release/disk.img` and `build/emutos/etos256uk.img`
(`project/reference/build-and-test.md` § "Building"). Hatari writes to the image, so work on a copy:

```sh
cp build/release/disk.img /tmp/stlx.img
```

1. **Start the bridge first**, in its own terminal, and leave it running. Hatari opens the serial path
   when it starts, so the link must exist by then:

   ```sh
   python3 tools/slip-host.py -v
   ```

   It prints the libslirp version and `pty /tmp/stlx-serial -> /dev/...`.

2. **Start Hatari** in a second terminal:

   ```sh
   hatari --machine megaste --cpuclock 16 --memsize 4 --monitor mono \
     --tos build/emutos/etos256uk.img --acsi 0=/tmp/stlx.img \
     --rs232-in /tmp/stlx-serial --rs232-out /tmp/stlx-serial
   ```

3. **Boot Linux.** On the EmuTOS desktop open drive C, double-click `NETLINUX.TTP` and press Return
   in the parameter dialog. (`LINUX.TTP` starts the kernel without networking.) It reads `NETLINUX.CFG`, which must **not** contain `getty=ttyS0`.

4. **At the shell prompt** (US keyboard layout):

   ```
   slipup
   ping -c 5 10.0.2.2
   nc example.com 80
   ```

   then type `HEAD / HTTP/1.0` and press Return twice. A line starting with `HTTP/` means that name
   resolution, NAT and TCP all work.

5. **The demo**, when that server is up: `telnet towel.blinkenlights.nl` or
   `nc towel.blinkenlights.nl 23`.

6. **Finish** with `poweroff` on the ST, then Ctrl-C in the bridge's terminal. Its last line counts
   the packets.

Only one program can use `/tmp/stlx-serial`: stop `tools/serial-term.py` first.

### The same on a Mac without a checkout

`tools/mac-package.sh` packs the disk image, EmuTOS, the bridge, a start script and these documents
into `build/dist/stlx-mac-<version>.tar.gz`. Unpack it on the Mac and follow `START-HERE.md`:

```sh
brew install libslirp
python3 tools/slip-host.py -v      # window 1
./start-hatari.sh                  # window 2; HATARI=/path/to/binary if it isn't found
```

If macOS blocks the files: `xattr -dr com.apple.quarantine .` in the folder.

## Walkthrough 2: a real machine

Needed: stlx installed (README, "Installing on a machine"), a null-modem cable, a USB serial adapter.
The cable and the port are described in `project/reference/serial-line.md`.

**On the PC.** With RTS/CTS wired in the cable:

```sh
python3 tools/slip-host.py --device /dev/ttyUSB0 --rtscts          # Linux
python3 tools/slip-host.py --device /dev/cu.usbserial-XXXX --rtscts # macOS; ls /dev/cu.*
```

**On the ST:**

```
slipup
ping -c 100 10.0.2.2
cat /proc/tty/driver/atarist_mfp
ifconfig sl0
```

**Without RTS/CTS in the cable:** leave out `--rtscts` and use `slipup -n`. Both ends must agree.

> **Status, 2026-12-27:** `slip-host.py --device` has not been run on a real port yet, and there are no
> loss figures from a real line. The run, with its results table, is
> `backlog/20261227_mfp_serial_megaste_run.md`. Everything measured below is from Hatari.

## Commands

### `slipup` on the ST

```
slipup [-p] [-n] [-d DEV] [-a ADDR] [-g GATEWAY]
```

| Option | Meaning | Default |
| --- | --- | --- |
| `-p` | plain SLIP, no VJ header compression | CSLIP |
| `-n` | no RTS/CTS | RTS/CTS on |
| `-d DEV` | the port | `/dev/ttyS0` |
| `-a ADDR` | the ST's address | 10.0.2.15 |
| `-g GATEWAY` | peer and default route | 10.0.2.2 |

- The rate is fixed at 19200 8N1 and the MTU at 296.
- Every line it prints starts with `stlx slipup:`. Exit status 0 when `sl0` is up, 1 on an error, 2 on
  wrong usage.
- `slip-host.py` always uses its own addresses, so `-a` and `-g` are for some other peer.

**Taking the link down:** the line discipline lasts only while a program has the port open. That
program is `sliphold`. Find it with `ps` and `kill` it: `sl0` disappears and the port is free. A
reboot does the same.

### `tools/slip-host.py` on the PC

| Option | Meaning |
| --- | --- |
| `--pty LINK` | make a pty and link it at LINK, for Hatari (default `/tmp/stlx-serial`) |
| `--device DEV` | use a real port |
| `--baud N` | the port's rate (default 19200, the only one `slipup` uses) |
| `--rtscts` | RTS/CTS on the port |
| `--plain` | never send compressed headers |
| `--lib FILE` | the libslirp to load |
| `-v` | one line per packet |

It accepts compressed and plain packets whatever the options. `--plain` belongs with `slipup -p`.

## Reading the counters

**The bridge's last line:**

```
from the ST: 9 packets, 2 with compressed headers, 0 damaged; to the ST: 8, 1 compressed, 0 dropped
```

- `damaged`: frames from the ST with bad framing or a header that couldn't be rebuilt. On a real line
  this means lost or altered bytes.
- `dropped`: more than 64 packets were waiting for the line. TCP sends them again.

**`ifconfig sl0`: `overruns` is not an error count.** The kernel's `slip.c` adds the number of
VJ-compressed packets to that field, and puts compression misses into `collisions`. A healthy session
looks alarming:

```
RX packets:882 errors:0 dropped:0 overruns:762 frame:0
   compressed:762
TX packets:351 errors:0 dropped:0 overruns:231 carrier:0
   collisions:3 compressed:231
```

`overruns` equals `compressed` and `errors` is 0, so nothing was lost.

**`/proc/tty/driver/atarist_mfp`** has the port's own errors, `oe:` (overrun), `fe:` (frame), `pe:`,
`brk:` and `bo:`. Each appears **only when it is not zero**.

**Round-trip time.** A default ping is 84 bytes plus 2 of framing. At 19200 baud, 10 bits a byte, that
is 44.8 ms each way, so a real line can't answer in under about **90 ms**. Shorter times mean an
emulator: Hatari showed 49 ms with a 32 MHz CPU, and 175 to 415 ms in other runs. Its timing
says nothing about the real line. A full 296-byte packet takes about 155 ms each way.

## Troubleshooting

| Symptom | Likely cause and what to do |
| --- | --- |
| `slip-host: no libslirp found` | Install it, or `--lib FILE`. On a Mac, check that Python and the library have the same architecture. |
| Hatari starts, but the bridge never shows a packet | Hatari was started before the bridge, or without both `--rs232-in` and `--rs232-out`. Stop both and start the bridge first. |
| `slipup` works, but something else eats the bytes | `getty=ttyS0` is still in `NETLINUX.CFG`, or `serial-term.py` is on the same link. Check with `ps`, remove the word, reboot. |
| `slipup: the SLIP line discipline: failed` | The kernel has no SLIP: it is older than the networking release. |
| `slipup: default route: failed`, `File exists` | `sl0` is already up. Harmless: the link keeps working. |
| `slipup: /bin/sliphold: failed` | The root is older than the networking release. Install the current one. |
| `ping 10.0.2.2` works, names don't | The PC's own name server. Try `nc` with an address, and check `/etc/resolv.conf` on the ST for `10.0.2.3`. |
| `ping` to an internet host gets no answer | Expected on many systems: it needs unprivileged ICMP sockets on the PC. Test with `nc` instead. |
| Real line: nothing at all comes back | Try `ping -s 0 10.0.2.2`. If short packets get through, bytes are being lost. If none do, suspect the cable, the port name or the RTS/CTS settings. |
| Real line: pings work, TCP stalls | Bytes are being lost; compare `oe:` with the bridge's `damaged`. Try RTS/CTS, then `slipup -p` with `--plain`: a lost VJ packet also costs the packets after it. |
| The kernel panics on the first TCP packet | An address error in `slhc.c`: the kernel lacks patch 0013. |
| `ping` sends one packet and stops | The kernel lacks `CONFIG_POSIX_TIMERS` (patch 0014). |
| Programs fail with "out of memory" | `project/reference/memory-on-4mb.md` § "Diagnosing an allocation failure". |

To test the bridge's compression without an ST: `python3 tools/slip-vj-test.py`.

## How it works

### The ST side

- **Kernel:** `drivers/net/slip/slip.c` and `slhc.c` over the serial driver `atarist_mfp.c`, switched on
  by patch 0011 in `atarist_defconfig`.
- **`userland/slipup.c`** does the work of `slattach`, `ifconfig` and `route` in one program: raw
  19200 8N1, the SLIP line discipline, address, peer, MTU, interface up, default route, `lo`.
- **`userland/sliphold.c`** then stays behind with the port as its fd 0. It is 136 bytes without a C
  library. BusyBox's `slattach` would have stayed resident instead, with a 32 KB data block of its
  own (it would share BusyBox's text). `sliphold` must not touch any data, because without the C start-up code the data
  register `a5` isn't set.
- **MTU 296** is 256 bytes of data plus 40 of headers, so one packet holds the line for about 155 ms
  and typing stays usable.

### The PC side

libslirp is QEMU's maintained version of slirp. It speaks Ethernet frames, not SLIP, so the bridge adds:

1. **SLIP framing** (RFC 1055).
2. **VJ header compression** (RFC 1144), both directions. The packet limit is checked *before* the
   compressor, because a packet dropped after it would leave the two ends in different states.
3. **ARP.** The ST has no Ethernet address, so the bridge announces a made-up one at the start.
   Without that, libslirp drops the first reply while it waits for an ARP answer.

It waits with `select()`, not `poll()`, because `poll()` has not always worked on terminal devices on
macOS. The library is loaded through ctypes, so there is nothing to compile.

### Why this route

| Alternative | Why not |
| --- | --- |
| Classic slirp 1.0.17 | speaks SLIP itself, but it is unmaintained C that each host would have to build |
| PPP | needs pppd and `ppp_generic` on the ST, for nothing that is needed here |
| EtherNEC, NetUSBee | real hardware only: Hatari has no NE2000, so no automatic test |
| SCSI to Ethernet | no Linux driver to reuse |

The cost is in the TCP/IP stack, not in SLIP, so another transport would need the same memory.

## Cost

| | Without networking | With |
| --- | --- | --- |
| `vmlinux.bin` | 1,439,948 bytes | 2,145,740 bytes |
| `MemAvailable`, `sl0` up | | **792 KB** (floor: 700 KB) |
| Floppy set | 2 disks | 3 disks |

Every boot pays for the network stack, whether `slipup` is run or not. What was done to make it fit:
`project/reference/memory-on-4mb.md`.

## Testing

```sh
tools/slip-test.sh                  # no internet needed, about a minute
tools/slip-test.sh -N example.com   # also a name and an HTTP answer
```

It checks 20 pings with no loss, a line each way through `nc`, 16 KB there and back, that compressed
headers were used, and the 700 KB floor. Its exit status says which part failed (`-h`). Hatari
doesn't pace or lose bytes, so this proves the protocol, not the real line.

## Open

- Loss on a real line, with and without RTS/CTS: `backlog/20261227_mfp_serial_megaste_run.md`.
- Whether the kernel without networking is enough for a 2 MB STFM. No 2 MB run has been made.
