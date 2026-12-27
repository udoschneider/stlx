#!/usr/bin/env python3
"""The host end of stlx's SLIP line: user-mode NAT on a pty or a serial port.

Usage: tools/slip-host.py [--pty LINK | --device DEV] [options]

  --pty LINK     make a pty and symlink its slave at LINK for Hatari's
                 --rs232-in / --rs232-out (default /tmp/stlx-serial); start
                 this first, Hatari opens the path at start-up
  --device DEV   a real port instead (a null-modem cable to the ST), 19200 8N1
  --baud N       the port's rate (default 19200)
  --rtscts       RTS/CTS on the port (use it when the cable has the lines)
  --plain        send plain SLIP, never VJ-compressed headers (CSLIP)
  --lib FILE     the libslirp to load, if it isn't found by itself
  -v             a line per packet

On the ST, "slipup" brings sl0 up. The ST is 10.0.2.15; 10.0.2.2 is the
gateway (it answers ping, and a TCP connection to it reaches this machine's
127.0.0.1); 10.0.2.3 answers DNS with this machine's name server. Outbound
TCP and UDP go out as this user's own sockets: no root, no kernel SLIP, no
NAT rules, on Linux and macOS. Ping beyond 10.0.2.2 needs unprivileged ICMP
sockets on the host and may not work.

The TCP/IP side is libslirp, QEMU's maintained slirp, loaded through ctypes
(Debian/Ubuntu: libslirp0, macOS: brew install libslirp). It speaks Ethernet
frames; this program adds the SLIP framing (RFC 1055), VJ header compression
(RFC 1144) and the ARP replies. Received frames may be compressed or not.
Ctrl-C ends it with a line of counts.
"""
import argparse
import ctypes as C
import ctypes.util
import os
import select
import signal
import socket
import struct
import sys
import termios
import time
import tty

GUEST_IP = socket.inet_aton("10.0.2.15")
GUEST_MAC = b"\x52\x55\x0a\x00\x02\x0f"
SLIRP_MAC = b"\x52\x55\x0a\x00\x02\x02"
MTU = 296               # as userland/slipup.c sets on sl0
MAX_QUEUE = 64          # packets waiting for the line; more are dropped, TCP resends

END, ESC, ESC_END, ESC_ESC = 0xC0, 0xDB, 0xDC, 0xDD


def say(msg):
    print("slip-host: " + msg, flush=True)


# --- SLIP framing (RFC 1055) ---

def slip_encode(pkt):
    return (b"\xc0" + pkt.replace(b"\xdb", b"\xdb\xdd").replace(b"\xc0", b"\xdb\xdc") + b"\xc0")


class SlipDecoder:
    def __init__(self):
        self.buf = bytearray()
        self.esc = False
        self.bad = False

    def feed(self, data):
        """Yield (packet, damaged) for every complete frame in data."""
        for b in data:
            if b == END:
                if self.buf or self.bad:
                    yield bytes(self.buf), self.bad or self.esc
                self.buf, self.esc, self.bad = bytearray(), False, False
            elif self.esc:
                self.esc = False
                if b == ESC_END:
                    self.buf.append(END)
                elif b == ESC_ESC:
                    self.buf.append(ESC)
                else:
                    self.bad = True
            elif b == ESC:
                self.esc = True
            elif len(self.buf) > 4096:
                self.bad = True
            else:
                self.buf.append(b)


# --- VJ TCP/IP header compression (RFC 1144), as Linux's slhc.c speaks it ---

NEW_C, NEW_I, PUSH, NEW_S, NEW_A, NEW_W, NEW_U = 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01
SPECIAL_I = NEW_S | NEW_W | NEW_U          # echoed interactive traffic
SPECIAL_D = NEW_S | NEW_A | NEW_W | NEW_U  # one-way data
SPECIALS = 0x0F
FIN, SYN, RST, PSH, ACK, URG = 1, 2, 4, 8, 16, 32
SLOTS = 16


def ip_checksum(hdr):
    s = sum(struct.unpack("!%dH" % (len(hdr) // 2), hdr))
    while s >> 16:
        s = (s & 0xFFFF) + (s >> 16)
    return ~s & 0xFFFF


class Header:
    """The IP and TCP header of a packet, options included, as fields."""

    def __init__(self, pkt):
        self.ihl = (pkt[0] & 15) * 4
        t = self.ihl
        self.len = t + (pkt[t + 12] >> 4) * 4
        self.raw = bytearray(pkt[:self.len])
        self.total, self.id = struct.unpack_from("!HH", pkt, 2)
        self.seq, self.ack = struct.unpack_from("!II", pkt, t + 4)
        self.flags = pkt[t + 13]
        self.win, self.sum, self.urg = struct.unpack_from("!HHH", pkt, t + 14)

    @property
    def data(self):
        return self.total - self.len

    @property
    def conn(self):
        return bytes(self.raw[12:20] + self.raw[self.ihl:self.ihl + 4])

    def fixed(self):
        """What must not change for a packet to be compressed."""
        r, t = self.raw, self.ihl
        return (bytes(r[0:2]), bytes(r[6:10]), bytes(r[20:t]), r[t + 12], bytes(r[t + 20:]))

    def build(self):
        r, t = self.raw, self.ihl
        struct.pack_into("!HH", r, 2, self.total, self.id)
        struct.pack_into("!II", r, t + 4, self.seq, self.ack)
        r[t + 13] = self.flags
        struct.pack_into("!HHH", r, t + 14, self.win, self.sum, self.urg)
        r[10:12] = b"\0\0"
        struct.pack_into("!H", r, 10, ip_checksum(bytes(r[:t])))
        return bytes(r)


def is_tcp(pkt):
    """A whole, sane TCP/IPv4 packet."""
    if len(pkt) < 40 or pkt[0] >> 4 != 4 or pkt[9] != 6:
        return False
    ihl = (pkt[0] & 15) * 4
    if ihl < 20 or len(pkt) < ihl + 20 or struct.unpack_from("!H", pkt, 6)[0] & 0x3FFF:
        return False
    doff = (pkt[ihl + 12] >> 4) * 4
    return doff >= 20 and len(pkt) >= ihl + doff and struct.unpack_from("!H", pkt, 2)[0] == len(pkt)


class Compressor:
    def __init__(self):
        self.slots = []       # [slot number, Header], most recently used first
        self.last = None

    @staticmethod
    def num(n):
        return bytes([n]) if 0 < n < 256 else b"\0" + struct.pack("!H", n)

    def compress(self, pkt):
        if not is_tcp(pkt):
            return pkt
        h = Header(pkt)
        if h.flags & (SYN | FIN | RST | ACK) != ACK:
            return pkt
        for i, (slot, old) in enumerate(self.slots):
            if old.conn == h.conn:
                self.slots.insert(0, self.slots.pop(i))
                break
        else:
            if len(self.slots) < SLOTS:
                slot = len(self.slots)
            else:
                slot = self.slots.pop()[0]
            old = None
            self.slots.insert(0, [slot, h])
        out = self.delta(h, old, slot) if old else None
        self.slots[0][1] = h
        if out is None:
            # the whole packet, its protocol field carrying the slot number
            self.last = slot
            return bytes([pkt[0] | 0x70]) + pkt[1:9] + bytes([slot]) + pkt[10:]
        return out + pkt[h.len:]

    def delta(self, h, old, slot):
        if h.fixed() != old.fixed():
            return None
        ch, body = 0, b""
        if h.flags & URG:
            body += self.num(h.urg)
            ch |= NEW_U
        elif h.urg != old.urg:
            return None
        d = (h.win - old.win) & 0xFFFF
        if d:
            body += self.num(d)
            ch |= NEW_W
        da = (h.ack - old.ack) & 0xFFFFFFFF
        if da > 0xFFFF:
            return None
        if da:
            body += self.num(da)
            ch |= NEW_A
        ds = (h.seq - old.seq) & 0xFFFFFFFF
        if ds > 0xFFFF:
            return None
        if ds:
            body += self.num(ds)
            ch |= NEW_S
        if ch == 0:
            # only a data packet after a bare ACK; else a retransmission or
            # a window probe, which the far end must see whole
            if h.total == old.total or old.data != 0:
                return None
        elif ch in (SPECIAL_I, SPECIAL_D):
            return None     # the real thing would be read as the shorthand
        elif ch == NEW_S | NEW_A and ds == da == old.data:
            ch, body = SPECIAL_I, b""
        elif ch == NEW_S and ds == old.data:
            ch, body = SPECIAL_D, b""
        d = (h.id - old.id) & 0xFFFF
        if d != 1:
            body += self.num(d)
            ch |= NEW_I
        if h.flags & PSH:
            ch |= PUSH
        head = b""
        if slot != self.last:
            head = bytes([slot])
            ch |= NEW_C
            self.last = slot
        return bytes([0x80 | ch]) + head + struct.pack("!H", h.sum) + body


class Decompressor:
    def __init__(self):
        self.slots = {}
        self.cur = None       # None: toss until a packet names its slot

    def damaged(self):
        self.cur = None

    def decompress(self, pkt):
        """The IP packet, or None when it can't be rebuilt."""
        if pkt[0] & 0x80:
            try:
                return self.expand(pkt)
            except (IndexError, struct.error):
                self.damaged()
                return None
        if pkt[0] & 0xF0 == 0x70:
            slot = pkt[9] if len(pkt) > 9 else SLOTS
            pkt = bytes([pkt[0] & 0x4F]) + pkt[1:9] + b"\x06" + pkt[10:]
            if slot >= SLOTS or not is_tcp(pkt):
                self.damaged()
                return None
            self.slots[slot] = Header(pkt)
            self.cur = slot
        return pkt

    def expand(self, pkt):
        ch, i = pkt[0], 1
        if ch & NEW_C:
            self.cur = pkt[1]
            i = 2
        h = self.slots.get(self.cur)
        if h is None:
            self.damaged()
            return None

        def num():
            nonlocal i
            if pkt[i]:
                i += 1
                return pkt[i - 1]
            i += 3
            return struct.unpack_from("!H", pkt, i - 2)[0]

        h.sum = struct.unpack_from("!H", pkt, i)[0]
        i += 2
        h.flags = h.flags | PSH if ch & PUSH else h.flags & ~PSH
        if ch & SPECIALS == SPECIAL_I:
            h.ack = (h.ack + h.data) & 0xFFFFFFFF
            h.seq = (h.seq + h.data) & 0xFFFFFFFF
        elif ch & SPECIALS == SPECIAL_D:
            h.seq = (h.seq + h.data) & 0xFFFFFFFF
        else:
            if ch & NEW_U:
                h.flags |= URG
                h.urg = num()
            else:
                h.flags &= ~URG
            if ch & NEW_W:
                h.win = (h.win + num()) & 0xFFFF
            if ch & NEW_A:
                h.ack = (h.ack + num()) & 0xFFFFFFFF
            if ch & NEW_S:
                h.seq = (h.seq + num()) & 0xFFFFFFFF
        h.id = (h.id + (num() if ch & NEW_I else 1)) & 0xFFFF
        if i > len(pkt):
            raise IndexError
        h.total = h.len + len(pkt) - i
        return h.build() + pkt[i:]


# --- libslirp through ctypes (its libslirp.h, SlirpConfig version 4) ---

READ_CB = C.CFUNCTYPE(C.c_ssize_t, C.c_void_p, C.c_size_t, C.c_void_p)
MSG_CB = C.CFUNCTYPE(None, C.c_char_p, C.c_void_p)
CLOCK_CB = C.CFUNCTYPE(C.c_int64, C.c_void_p)
TIMER_NEW_CB = C.CFUNCTYPE(C.c_void_p, C.c_void_p, C.c_void_p, C.c_void_p)
TIMER_FREE_CB = C.CFUNCTYPE(None, C.c_void_p, C.c_void_p)
TIMER_MOD_CB = C.CFUNCTYPE(None, C.c_void_p, C.c_int64, C.c_void_p)
FD_CB = C.CFUNCTYPE(None, C.c_int, C.c_void_p)
NOTIFY_CB = C.CFUNCTYPE(None, C.c_void_p)
INIT_CB = C.CFUNCTYPE(None, C.c_void_p, C.c_void_p)
TIMER_NEW2_CB = C.CFUNCTYPE(C.c_void_p, C.c_int, C.c_void_p, C.c_void_p)
ADD_POLL_CB = C.CFUNCTYPE(C.c_int, C.c_int, C.c_int, C.c_void_p)
REVENTS_CB = C.CFUNCTYPE(C.c_int, C.c_int, C.c_void_p)


class SlirpCb(C.Structure):
    _fields_ = [
        ("send_packet", READ_CB), ("guest_error", MSG_CB), ("clock_get_ns", CLOCK_CB),
        ("timer_new", TIMER_NEW_CB), ("timer_free", TIMER_FREE_CB), ("timer_mod", TIMER_MOD_CB),
        ("register_poll_fd", FD_CB), ("unregister_poll_fd", FD_CB), ("notify", NOTIFY_CB),
        ("init_completed", INIT_CB), ("timer_new_opaque", TIMER_NEW2_CB),
        ("register_poll_socket", FD_CB), ("unregister_poll_socket", FD_CB),
    ]




class InAddr(C.Structure):
    _fields_ = [("s_addr", C.c_uint32)]


class In6Addr(C.Structure):
    _fields_ = [("w", C.c_uint32 * 4)]


class SlirpConfig(C.Structure):
    _fields_ = [
        ("version", C.c_uint32), ("restricted", C.c_int), ("in_enabled", C.c_bool),
        ("vnetwork", InAddr), ("vnetmask", InAddr), ("vhost", InAddr),
        ("in6_enabled", C.c_bool), ("vprefix_addr6", In6Addr), ("vprefix_len", C.c_uint8),
        ("vhost6", In6Addr), ("vhostname", C.c_char_p), ("tftp_server_name", C.c_char_p),
        ("tftp_path", C.c_char_p), ("bootfile", C.c_char_p), ("vdhcp_start", InAddr),
        ("vnameserver", InAddr), ("vnameserver6", In6Addr), ("vdnssearch", C.c_void_p),
        ("vdomainname", C.c_char_p), ("if_mtu", C.c_size_t), ("if_mru", C.c_size_t),
        ("disable_host_loopback", C.c_bool), ("enable_emu", C.c_bool),
        ("outbound_addr", C.c_void_p), ("outbound_addr6", C.c_void_p),
        ("disable_dns", C.c_bool), ("disable_dhcp", C.c_bool),
        ("mfr_id", C.c_uint32), ("oob_eth_addr", C.c_uint8 * 6),
    ]


def load_libslirp(path):
    names = [path] if path else [
        ctypes.util.find_library("slirp"), "libslirp.so.0",
        "/opt/homebrew/lib/libslirp.dylib", "/usr/local/lib/libslirp.dylib",
        "/opt/local/lib/libslirp.dylib"]
    for n in names:
        if not n:
            continue
        try:
            lib = C.CDLL(n)
        except OSError:
            continue
        lib.slirp_new.restype = C.c_void_p
        lib.slirp_new.argtypes = [C.POINTER(SlirpConfig), C.POINTER(SlirpCb), C.c_void_p]
        lib.slirp_input.argtypes = [C.c_void_p, C.c_char_p, C.c_int]
        lib.slirp_pollfds_fill.argtypes = [C.c_void_p, C.POINTER(C.c_uint32), ADD_POLL_CB, C.c_void_p]
        lib.slirp_pollfds_poll.argtypes = [C.c_void_p, C.c_int, REVENTS_CB, C.c_void_p]
        lib.slirp_cleanup.argtypes = [C.c_void_p]
        lib.slirp_version_string.restype = C.c_char_p
        return lib
    say("no libslirp found: apt install libslirp0, or brew install libslirp, or --lib FILE")
    sys.exit(2)


class Slirp:
    """libslirp as a source and sink of IPv4 packets."""

    IN, OUT, PRI, ERR, HUP = 1, 2, 4, 8, 16
    TO_POLL = ((IN, select.POLLIN), (OUT, select.POLLOUT), (PRI, select.POLLPRI))
    FROM_POLL = TO_POLL + ((ERR, select.POLLERR), (HUP, select.POLLHUP), (ERR, select.POLLNVAL))

    def __init__(self, lib, deliver):
        self.lib = lib
        self.deliver = deliver
        self.frames = []        # Ethernet frames to hand back outside the callback
        self.fds = []
        self.cb = SlirpCb(
            READ_CB(self.send_packet),
            MSG_CB(lambda msg, _: say("libslirp: " + msg.decode("latin-1"))),
            CLOCK_CB(lambda _: time.monotonic_ns()),
            TIMER_NEW_CB(lambda *_: 1), TIMER_FREE_CB(lambda *_: None), TIMER_MOD_CB(lambda *_: None),
            FD_CB(lambda *_: None), FD_CB(lambda *_: None), NOTIFY_CB(lambda _: None),
            INIT_CB(lambda *_: None), TIMER_NEW2_CB(lambda *_: 1),
            FD_CB(lambda *_: None), FD_CB(lambda *_: None))
        self.add_poll = ADD_POLL_CB(self._add_poll)
        self.revents = REVENTS_CB(self._revents)

        def addr(a):
            return InAddr(int.from_bytes(socket.inet_aton(a), sys.byteorder))
        self.cfg = SlirpConfig(
            version=4, in_enabled=True, vnetwork=addr("10.0.2.0"), vnetmask=addr("255.255.255.0"),
            vhost=addr("10.0.2.2"), vdhcp_start=addr("10.0.2.15"), vnameserver=addr("10.0.2.3"),
            if_mtu=MTU, if_mru=1500, disable_dhcp=True)
        self.h = lib.slirp_new(C.byref(self.cfg), C.byref(self.cb), None)
        if not self.h:
            say("slirp_new failed")
            sys.exit(2)
        # tell libslirp the ST's (made up) Ethernet address now: it drops a
        # reply that waits a second for an ARP answer
        self.frames.append(SLIRP_MAC + GUEST_MAC + b"\x08\x06\0\1\x08\0\6\4\0\2" + GUEST_MAC
                           + GUEST_IP + SLIRP_MAC + socket.inet_aton("10.0.2.2"))

    def send_packet(self, buf, length, _):
        frame = C.string_at(buf, length)
        kind = frame[12:14]
        if kind == b"\x08\x00":
            total = struct.unpack_from("!H", frame, 16)[0]
            self.deliver(frame[14:14 + total])      # without Ethernet's padding
        elif kind == b"\x08\x06" and frame[20:22] == b"\0\1" and frame[38:42] == GUEST_IP:
            self.frames.append(frame[6:12] + GUEST_MAC + frame[12:20] + b"\0\2"
                               + GUEST_MAC + GUEST_IP + frame[22:32])
        return length

    def input(self, ip):
        frame = SLIRP_MAC + GUEST_MAC + b"\x08\x00" + ip
        self.lib.slirp_input(self.h, frame, len(frame))

    def _add_poll(self, fd, events, _):
        self.fds.append([fd, sum(p for s, p in self.TO_POLL if events & s), 0])
        return len(self.fds) - 1

    def _revents(self, idx, _):
        got = self.fds[idx][2] if 0 <= idx < len(self.fds) else 0
        out = 0
        for s, p in self.FROM_POLL:
            if got & p:
                out |= s
        return out

    def fill(self):
        self.fds = []
        timeout = C.c_uint32(1000)
        self.lib.slirp_pollfds_fill(self.h, C.byref(timeout), self.add_poll, None)
        return min(timeout.value, 1000)

    def poll(self, error):
        self.lib.slirp_pollfds_poll(self.h, int(error), self.revents, None)
        while self.frames:
            f = self.frames.pop(0)
            self.lib.slirp_input(self.h, f, len(f))


# --- the line ---

def open_line(args):
    if args.device:
        fd = os.open(args.device, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
        tty.setraw(fd)
        a = termios.tcgetattr(fd)
        a[2] |= termios.CLOCAL | termios.CREAD
        a[2] = a[2] | termios.CRTSCTS if args.rtscts else a[2] & ~termios.CRTSCTS
        a[4] = a[5] = getattr(termios, "B%d" % args.baud)
        termios.tcsetattr(fd, termios.TCSAFLUSH, a)
        say("%s at %d baud%s" % (args.device, args.baud, ", RTS/CTS" if args.rtscts else ""))
        return fd, None
    master, slave = os.openpty()        # the slave stays open: no EIO while Hatari is away
    tty.setraw(slave)
    os.set_blocking(master, False)
    if os.path.islink(args.pty):
        os.unlink(args.pty)
    os.symlink(os.ttyname(slave), args.pty)
    say("pty %s -> %s; start Hatari with --rs232-in %s --rs232-out %s"
        % (args.pty, os.ttyname(slave), args.pty, args.pty))
    return master, slave


def describe(ip):
    proto = {1: "icmp", 6: "tcp", 17: "udp"}.get(ip[9], str(ip[9]))
    return "%s %s -> %s, %d bytes" % (proto, socket.inet_ntoa(ip[12:16]), socket.inet_ntoa(ip[16:20]), len(ip))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    where = ap.add_mutually_exclusive_group()
    where.add_argument("--pty", default="/tmp/stlx-serial")
    where.add_argument("--device")
    ap.add_argument("--baud", type=int, default=19200)
    ap.add_argument("--rtscts", action="store_true")
    ap.add_argument("--plain", action="store_true")
    ap.add_argument("--lib")
    ap.add_argument("-v", action="store_true", dest="verbose")
    args = ap.parse_args()

    lib = load_libslirp(args.lib)
    say("libslirp %s, %s" % (lib.slirp_version_string().decode(), "SLIP" if args.plain else "CSLIP"))
    n = dict.fromkeys(("from_st", "from_st_vj", "to_st", "to_st_vj", "damaged", "dropped"), 0)
    comp, decomp, dec = Compressor(), Decompressor(), SlipDecoder()
    queue, out = [], b""

    def deliver(ip):
        if len(queue) >= MAX_QUEUE:
            n["dropped"] += 1       # before the compressor sees it: its state must match the ST's
            return
        if args.verbose:
            say("> " + describe(ip))
        pkt = ip if args.plain else comp.compress(ip)
        n["to_st"] += 1
        n["to_st_vj"] += pkt[0] >> 7
        queue.append(slip_encode(pkt))

    line, _slave = open_line(args)
    slirp = Slirp(lib, deliver)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    try:
        while True:
            timeout = slirp.fill()
            poller = select.poll()
            want = {}
            for fd, ev, _ in slirp.fds:
                want[fd] = want.get(fd, 0) | ev
            for fd, ev in want.items():
                poller.register(fd, ev)
            if not out and queue:
                out = queue.pop(0)
            poller.register(line, select.POLLIN | (select.POLLOUT if out else 0))
            got = dict(poller.poll(timeout))
            for entry in slirp.fds:
                entry[2] = got.get(entry[0], 0)
            ev = got.get(line, 0)
            if ev & select.POLLIN:
                try:
                    data = os.read(line, 4096)
                except BlockingIOError:
                    data = b""
                for pkt, damaged in dec.feed(data):
                    vj = pkt[:1] >= b"\x80"
                    ip = None if damaged or not pkt else decomp.decompress(pkt)
                    if ip is None or len(ip) < 20 or ip[0] >> 4 != 4:
                        decomp.damaged()
                        n["damaged"] += 1
                        continue
                    n["from_st"] += 1
                    n["from_st_vj"] += vj
                    if args.verbose:
                        say("< " + describe(ip) + (" (compressed)" if vj else ""))
                    slirp.input(ip)
            elif ev & (select.POLLHUP | select.POLLERR):
                say("the line is gone")
                return 1
            if ev & select.POLLOUT and out:
                try:
                    out = out[os.write(line, out):]
                except BlockingIOError:
                    pass
            slirp.poll(False)
    except KeyboardInterrupt:
        pass
    finally:
        if not args.device and os.path.islink(args.pty):
            os.unlink(args.pty)
        say("from the ST: %(from_st)d packets, %(from_st_vj)d with compressed headers, %(damaged)d damaged; "
            "to the ST: %(to_st)d, %(to_st_vj)d compressed, %(dropped)d dropped" % n)
    return 0


if __name__ == "__main__":
    sys.exit(main())
