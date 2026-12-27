---
type: code
band: later
refinement_state: raw
summary: |
  The host side of stlx's serial line as tools that run on the maintainer's Linux and macOS
  machines, not only in CI: transfer and login against Hatari or a real port, and the network end
  for (C)SLIP (user-mode NAT on a pty, or kernel SLIP and routing on Linux). macOS has no SLIP in
  its kernel, so the portable route is user space.
---

# Host tools for Linux and macOS: the other end of the serial line

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-27 |

## 2026-12-27: Initial thought

Maintainer's request, made while the MFP tty item was waiting for its Mega STE run: "host" tools
for Linux and macOS, for example the Hatari host side for CSLIP and routing, and documented.

**What "host side" means here.** Everything stlx does over the modem port needs a program at the
other end. That program runs on the maintainer's PC, either against Hatari's RS232 (a pty) or
against a USB serial adapter and a null-modem cable to the Mega STE. So far each item has written
its own, for Linux and for CI:

| Need | Today | Where it runs |
| --- | --- | --- |
| Byte transfer with checksums | `tools/serial-xfer.py` (`--pty` for Hatari, `--device` for a port) | Linux, Python stdlib |
| Log in, drive a shell | `tools/serial-login.py` (Hatari pty only) | Linux, Python stdlib |
| A terminal on the line | nothing stlx-specific: `picocom`, `screen`, `minicom`, `cu` | either |
| The network end for SLIP/CSLIP | planned in `completed/20261227_slip_networking.md`: slirp on a pty | Linux, nothing written |
| Routing the ST's packets onward | not decided | — |

The thought: make this one documented set of host tools that runs on **Linux and macOS**, is
tested in CI on Linux, and covers both targets (Hatari and the real machine) with the same
commands. The MFP item's Mega STE run (criterion 4) is the first time a person, not CI, runs the
host side; that person may sit at a Mac.

### The parts

1. **Serial transfer and login.** `serial-xfer.py` and `serial-login.py` use only `os.openpty`,
   `termios`, `tty` and `select`, all of which exist on macOS. Probably small differences, none
   verified:
   - Device names: on macOS a USB adapter appears twice. Use `/dev/cu.usbserial-*`; the
     `/dev/tty.*` node blocks on open until DCD is asserted.
   - `termios.CRTSCTS`: macOS defines it as `CCTS_OFLOW | CRTS_IFLOW`; check that Python exposes
     it there.
   - Ptys are `/dev/ttys00N`; `os.ttyname` and the symlink trick for Hatari should still work.
   - `serial-login.py` could take `--device` as `serial-xfer.py` does, so the login check runs
     against the machine too.

2. **The SLIP/CSLIP network end.** This part decides the shape of the thought.
   - **Linux with root:** `slattach -p cslip -s 19200 /dev/ttyUSB0` (or the pty), `ip addr` /
     `ip route` on `sl0`, and NAT with nftables masquerade. That uses the kernel's own SLIP and VJ
     compression, so CSLIP comes for free. It needs root, `slattach` from net-tools, and the
     `slip` module. Not CI-friendly; fine on the maintainer's box.
   - **User-mode NAT, no root, both systems:** the classic `slirp` program (Danny Gasparovski,
     1995; Debian still packages 1.0.17) speaks SLIP and CSLIP on a tty and NATs in user space.
     That is what the SLIP item planned for Hatari. Open: whether it builds and runs on current
     macOS (it is old C), and whether Homebrew or MacPorts carries it.
   - **libslirp** (QEMU's maintained fork; `libslirp-dev` on Debian, `brew install libslirp`)
     does the NAT, DHCP and DNS forwarding, but knows nothing about SLIP framing or VJ
     compression. A small bridge (pty or serial port ↔ SLIP framing ↔ libslirp) would be portable
     and maintained. CSLIP would then mean writing RFC 1144 decompression and compression into
     the bridge, or the ST using plain SLIP. Plain SLIP costs about 40 bytes of headers per
     packet, which is noticeable at 1.9 KB/s.
   - **Addressing:** slirp's convention (ST 10.0.2.15, gateway 10.0.2.2, DNS 10.0.2.3) is what
     NeoST's built-in NAT also uses. Keeping it means one `/etc` on the ST for every host route.
   - **macOS has no SLIP in its kernel**, so the kernel route is Linux only. On a Mac the
     user-mode route is the only one, short of a Linux VM.

3. **Routing beyond NAT** (the ST reachable from the LAN, not just making outbound
   connections): Linux kernel SLIP plus forwarding and a route on the LAN's router. The SLIP item
   is client-only by decision ("Anything listening: telnetd, inetd, ptys" is out of scope), so
   this may be a non-goal; it is listed so a spar can strike it explicitly.

4. **Documentation.** A "Host side" section in `README.md`: which tool for which target, the
   Linux and macOS commands side by side, cable and adapter notes (a null modem with RTS/CTS
   crossed; how the adapter chip behaves after CTS drops), and what CI covers versus what was
   only run by hand.

### Constraints to keep

- Python stdlib only for the scripts, as the existing ones are: nothing to install on a Mac
  beyond Python 3 and Hatari.
- CI runs on Linux. macOS support is "run by hand, recorded", unless a macOS runner shows up.
- The scripts run on the host, outside the build container (unlike the compilers). They must not
  assume `podman` or the container's paths.
- No root for anything CI runs.

### Open questions for the spar

- Is this its own item, or does it fold into `slip_networking` (part 2) and the MFP item's Mega
  STE run (part 1)? Its own item buys one place for host-side docs; folding it in avoids an item
  with no ST-side change.
- CSLIP or plain SLIP on the ST, once the host-side cost of CSLIP is known: classic slirp on
  macOS, or VJ code in a libslirp bridge.
- Does the maintainer use macOS for the Mega STE sessions? That decides whether macOS is a
  criterion or a nice-to-have.
- Which terminal to document (`picocom` exists on both systems; `screen` ships with macOS).

## References

- `completed/20261227_slip_networking.md`: "The host side: slirp, the same on both targets"; its
  criteria 1-3 are what part 2 must serve.
- `completed/20261227_mfp_serial_tty.md`: `tools/serial-xfer.py`, `tools/serial-login.py`, the
  Hatari facts (pty for `--rs232-in`, no RTS to the host, no baud pacing), and the Mega STE
  runbook that is the first manual use of the host side.
- Vault: `raw/habib256-neost-2026-12.md` (NeoST's built-in user-mode NAT, 10.0.2.x addressing),
  `wiki/Atari ST Networking.md` (ClaudeST's TCP over Hatari's serial port).
- RFC 1055 (SLIP), RFC 1144 (VJ header compression); libslirp:
  <https://gitlab.freedesktop.org/slirp/libslirp>.

## 2026-12-27: serial-term.py, the first host tool for people

For the maintainer's own Hatari session there was no terminal for the pty: socat and picocom are
not installed on the dev server, and a Mac has neither by default. A terminal program can't open
the pty slave next to Hatari, because two readers on one slave split the bytes between them.
`tools/serial-term.py` makes the pty, links the slave for Hatari's `--rs232-in` / `--rs232-out`,
and connects the user's terminal to the master. It uses the Python standard library only
(Ctrl-] quits). Tested on Linux by logging in to the release `disk.img`; not yet tried on
macOS. It belongs in part 1 of this thought.

## 2026-12-27: serial-term.py works on macOS

The maintainer logged in through it on a Mac. Hatari's RS232 was pointed at `/tmp/stlx-serial`,
which linked to `/dev/ttys024`. No code changes were needed. The macOS half of the "transfer and
login" tools is settled. The SLIP/CSLIP end is still open.

## 2026-12-27: The SLIP/CSLIP end exists: tools/slip-host.py

Built in `completed/20261227_slip_networking.md`: libslirp loaded through ctypes, with SLIP framing and
VJ compression in Python, for a pty or a real port. The maintainer reached the internet through it
from Hatari with the package made for the Mac. That answers part 2 of this thought (user space, CSLIP
included). A real serial port has not been tried yet.
