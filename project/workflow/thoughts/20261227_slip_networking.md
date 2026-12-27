---
type: code
band: later
depends_on: [mfp_serial_tty]
summary: |
  TCP/IP in the default kernel over CSLIP on the MFP serial port: ping to the host and outbound
  nc/telnet (towel.blinkenlights.nl as the demo) through slirp on the host. Same path in Hatari
  (RS232 to a pty) and on the Mega STE (null modem, or an ESP SLIP-WiFi router). Memory floor
  1024 KB MemAvailable on 4 MB. EtherNEC/NetUSBee later.
---

# Networking over SLIP on the MFP serial port

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-27 |

## 2026-12-27: Initial thought

**Why:** "it's Linux, and it would be cool". No functional need pulls on it, so cost decides the
design: the cheapest path that gives a visible demo.

**What counts as working (maintainer):** `ping` from stlx, and outbound `telnet`/`nc` to
towel.blinkenlights.nl. That makes stlx a client only: no telnetd, no inetd, no ptys, nothing
listening. towel is someone else's server and its availability has come and gone, so it is the
demo, not a criterion. The binary check is `nc` to a listener on the host.

### Transport options weighed

| Route | Verdict |
| --- | --- |
| **CSLIP over the MFP serial port** | Chosen. Small (`slip.c` plus the stack), no pppd, and the only route that runs in Hatari *and* on the real machine. Needs the tty driver (`backlog/20261227_mfp_serial_tty.md`). |
| EtherNEC / NetUSBee (NE2000 on the cartridge port) | Later. One path (NetUSBee uses the same NE2000 driver), mainline `CONFIG_ATARI_ETHERNEC`, polled off MFP Timer D, already named in the initiative. Real hardware only: Hatari has no NE2000, so CI never runs it. Note it uses Timer D, which also clocks the USART. |
| PPP | Rejected for now: pppd in userland plus `ppp_generic`, more cost than SLIP for nothing these criteria need. |
| SCSI→Ethernet (DaynaPORT via BlueSCSI/ZuluSCSI) | Parked: no Linux DaynaPORT driver to reuse, polled ACSI shared with the floppy DMA, and the Mega STE needs an ICD-style ACSI→SCSI adapter. |

### The host side: slirp, the same on both targets

- **Hatari:** RS232 to a pty, `slirp` on the other end. That gives SLIP, NAT and a DNS
  forwarder in user space, with no root, no `slattach` and no iptables, so it fits `tools/` and
  CI. Prior art: ClaudeST tunnels TCP over Hatari's emulated serial port in its test harness
  (vault `wiki/Atari ST Networking.md`).
- **Mega STE:** a null-modem cable to the same slirp on a Linux box. Or an ESP8266/ESP32
  SLIP-to-WiFi router, so the ST is on WiFi with no PC involved.
- Throughput at 19200 is about 2 KB/s, enough for the towel animation. fbcon redraw is the
  likelier bottleneck (`thoughts/20261203_console_output_cost.md`).

### Memory: default kernel, with a floor

Maintainer's decision: networking goes into the **one default kernel**, not a second image. This
item adds a binding floor so the cost is decided rather than drifted into: with NET, INET, SLIP
and the MFP tty built in and `sl0` up, `MemAvailable` in rootinit on the Mega STE 4 MB
configuration stays **≥ 1024 KB** (1440 KB before, `completed/20261203_fbcon_st_console.md`).
If it costs more, the item reports the number and the choice is between trimming (no IPv6, no
`PACKET`, no netfilter, `BASE_SMALL`, small socket buffers) and a separate image. Every stlx
config today has `# CONFIG_NET is not set`.

### Userland

BusyBox `ping`, `nc`, `telnet`, `ifconfig`/`route` (or `ip`), `/etc/resolv.conf` pointing at
slirp's DNS, and a way to bring `sl0` up. The `slattach` equivalent is a line discipline set on
the tty, so check what BusyBox offers (`slattach` applet) before writing anything.

### Open questions

- Does this close the initiative's open 2 MB / 8 MHz STFM question against networking, or does
  the STFM get a kernel without NET?
- Packet loss on the Mega STE depends on the tty item's measured overrun rate. Criteria here
  should state Hatari loss and real-hardware loss separately.

## References

- `backlog/20261227_mfp_serial_tty.md`: the transport, and the MFPSPD spawn-out.
- `backlog/20261203_atari_st_nommu_linux.md`: "Network: later. EtherNEC / NetUSBee …", and
  "Networking (EtherNEC / NetUSBee); own thought when the shell works".
- `completed/20261203_fbcon_st_console.md`: the 1440 KB `MemAvailable` baseline.
- Vault: `wiki/Atari ST Networking.md` (EtherNE/EtherNEC, STinG, ClaudeST serial tunnelling).
