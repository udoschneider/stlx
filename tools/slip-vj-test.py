#!/usr/bin/env python3
"""Check tools/slip-host.py's framing and VJ code without an ST: random TCP
packets must come back byte for byte through compressor, SLIP framing and
decompressor, most of them compressed. Exit status 0 passed, 1 failed."""
import importlib.util
import os
import random
import struct
import sys

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("slip_host", os.path.join(here, "slip-host.py"))
sh = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True
spec.loader.exec_module(sh)


def packet(c, data, flags):
    tcp = struct.pack("!HHIIBBHHH", c["port"], 80, c["seq"], c["ack"], 0x50, flags, c["win"],
                      random.randrange(65536), c["urg"] if flags & sh.URG else 0) + data
    ip = bytearray(struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(tcp), c["id"], 0x4000, 64, 6, 0,
                               b"\x0a\0\2\x0f", b"\x0a\0\2\2"))
    struct.pack_into("!H", ip, 10, sh.ip_checksum(bytes(ip)))
    return bytes(ip) + tcp


random.seed(1)
comp, decomp, dec = sh.Compressor(), sh.Decompressor(), sh.SlipDecoder()
conns = [dict(port=1000 + i, seq=random.getrandbits(32), ack=random.getrandbits(32), win=5000, urg=7,
              id=random.getrandbits(16)) for i in range(20)]     # more than the 16 slots
total = small = 0
c = conns[0]
for i in range(20000):
    if random.random() < 0.1:
        c = random.choice(conns)
    data = os.urandom(random.choice((0, 0, 1, 40, 256)))
    flags = sh.ACK | random.choice((0, sh.PSH)) | (sh.URG if random.random() < 0.02 else 0)
    if random.random() < 0.01:
        flags |= random.choice((sh.SYN, sh.FIN))
    p = packet(c, data, flags)
    wire = sh.slip_encode(comp.compress(p))
    got = [decomp.decompress(q) for q, bad in dec.feed(wire) if not bad]
    if got != [p]:
        print("packet %d differs:\n %s\n %s" % (i, p.hex(), [g and g.hex() for g in got]))
        sys.exit(1)
    total += 1
    small += len(wire) < len(p) - 20
    c["seq"] = (c["seq"] + random.choice((len(data), len(data), 0, 70000))) & 0xFFFFFFFF
    c["ack"] = (c["ack"] + random.choice((0, len(data), 300))) & 0xFFFFFFFF
    c["win"] = random.choice((c["win"], random.randrange(65536)))
    c["id"] = (c["id"] + random.choice((1, 1, 1, 5, 0))) & 0xFFFF
print("slip-vj-test: %d packets identical, %d of them compressed" % (total, small))
sys.exit(0 if small > total // 3 else 1)
