---
type: code
priority: Should Have
band: later
depends_on: [mfp_serial_tty]
---

# Networking over SLIP on the MFP serial port

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-27 |
| Backlog | 2026-12-27 |
| Active  | 2026-12-27 |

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
| **CSLIP over the MFP serial port** | Chosen. Small (`slip.c` plus the stack), no pppd, and the only route that runs in Hatari *and* on the real machine. Needs the tty driver (`completed/20261227_mfp_serial_tty.md`). |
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

- `completed/20261227_mfp_serial_tty.md`: the transport, and the MFPSPD spawn-out.
- `backlog/20261203_atari_st_nommu_linux.md`: "Network: later. EtherNEC / NetUSBee …", and
  "Networking (EtherNEC / NetUSBee); own thought when the shell works".
- `completed/20261203_fbcon_st_console.md`: the 1440 KB `MemAvailable` baseline.
- Vault: `wiki/Atari ST Networking.md` (EtherNE/EtherNEC, STinG, ClaudeST serial tunnelling).

## 2026-12-27: Promoted to backlog

Maintainer: promote, type code, Should Have, criteria accepted as drafted, then "proceed": no
separate second-pass round on this item. The domain-canonicality pass on
`completed/20261227_mfp_serial_tty.md` covers the transport underneath it. Real-hardware packet loss
depends on that item's Mega STE measurement and on `thoughts/20261227_mfp_irq_priority_split.md`,
so criterion 5 records numbers rather than setting a threshold. The open questions of the initial
thought (the STFM and networking; Hatari vs. real-hardware loss stated separately) carry forward;
the second is answered by criteria 1 and 5.

## Acceptance criteria

- [ ] Hatari: a `tools/` script connects Hatari's RS232 to a pty with slirp on the other end;
      `sl0` comes up with CSLIP from one command or at boot; `ping -c 20` to slirp's gateway shows
      0 % loss.
- [ ] Hatari: `nc` on stlx connects by IP through slirp to a listener on the host and exchanges a
      line in each direction; runs in CI without internet access.
- [ ] By hand on the maintainer's machine: a name resolves through slirp's DNS and `nc` / `telnet`
      reaches an internet host by name (towel.blinkenlights.nl is the demo, not the pass
      condition).
- [ ] With NET, INET, SLIP and the MFP tty in the default kernel and `sl0` up, `MemAvailable` in
      rootinit on the Mega STE 4 MB configuration is ≥ 1024 KB; the number is recorded.
- [ ] Mega STE: `ping -c 100` to a host over a null-modem cable at 19200 runs; the loss rate is
      recorded (passes on recorded numbers, not on a threshold).

## Out of scope

- EtherNEC / NetUSBee (NE2000 on the cartridge port).
- PPP.
- DaynaPORT / SCSI→Ethernet.
- Anything listening: telnetd, inetd, ptys.
- IPv6.
- MFPSPD / RSVE speeds.
- The ESP8266/ESP32 SLIP-to-WiFi router (a demo, not a criterion).

## 2026-12-27: Now depends on the Mega STE run too

The tty driver (`mfp_serial_tty`) closed on its Hatari results. Its real-hardware criteria, the
error counts and the 64 KB runs with and without RTS/CTS, moved to
`backlog/20261227_mfp_serial_megaste_run.md`. This item's real-hardware loss criterion needs
those numbers, so it depends on that item as well.

## 2026-12-27: No longer depends on the Mega STE run

Maintainer's decision: `mfp_serial_megaste_run` comes out of `depends_on`, which reverses the section
above. Only criterion 5 needs real hardware. The item already keeps Hatari loss (criteria 1 and 2)
apart from real-hardware loss (criterion 5), so the kernel, the size check and the Hatari host side
don't have to wait for the machine. Criterion 5 passes on recorded numbers, and its steps join the
runbook in `backlog/20261227_mfp_serial_megaste_run.md`, so one hardware session covers both items.

## 2026-12-27: Activated

Maintainer: the five acceptance criteria and the out-of-scope list are still accurate, both
unchanged. Order of work: size first (criterion 4, the riskiest; if the 1024 KB floor can't be held,
the numbers go to the maintainer before any tool work), then the Hatari slirp script (criteria 1
and 2), then the steps for the by-hand internet check (criterion 3) and the runbook entry for the
Mega STE pings (criterion 5).

The baseline for criterion 4 is now **1336 KB** `MemAvailable`, with the MFP tty in the kernel, not
the 1440 KB the initial thought cites. That leaves 312 KB for networking.
