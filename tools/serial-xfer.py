#!/usr/bin/env python3
"""The host side of the serial transfer check; userland/sertest.c is the ST side.

Usage:
  serial-xfer.py --pty LINK [options]        a pty for Hatari: LINK becomes a
                                             symlink to its slave, hand it to
                                             hatari --rs232-in/--rs232-out
  serial-xfer.py --device DEV [options]      a real port (USB adapter, null modem)

Options:
  --baud B          line speed for --device (default 19200)
  --rtscts          RTS/CTS flow control on the host port (--device only)
  --send N          random bytes to send once the ST says STLX-READY (default:
                    the count the ST asks for)
  --expect FILE     what the ST sends after STLX-DATA; compared byte for byte
  --save FILE       keep what arrived from the ST here
  --wait S          seconds to wait for each STLX- line (default 600)
  --idle S          give up reading data after S seconds without a byte (default 15)

Prints one "serial-xfer:" line per step: the CRC-32 of what it sent, of what
it received, and whether that matches --expect. Exit status: 0 the data
from the ST matched (or no --expect), 1 mismatch or short, 2 setup or
protocol error (no STLX-READY / STLX-DATA within --wait).
"""
import argparse
import os
import select
import sys
import termios
import time
import tty
import zlib


def say(msg):
    print("serial-xfer: " + msg, flush=True)


def open_port(args):
    if args.pty:
        master, slave = os.openpty()
        tty.setraw(slave)
        tty.setraw(master)
        name = os.ttyname(slave)
        try:
            os.unlink(args.pty)
        except FileNotFoundError:
            pass
        os.symlink(name, args.pty)
        say("pty %s -> %s" % (args.pty, name))
        # the slave stays open here too, so the master never sees a hangup
        # between Hatari's opens and closes
        return master, slave
    fd = os.open(args.device, os.O_RDWR | os.O_NOCTTY)
    tty.setraw(fd)
    attr = termios.tcgetattr(fd)
    speed = getattr(termios, "B%d" % args.baud)
    attr[4] = attr[5] = speed
    attr[2] |= termios.CLOCAL | termios.CREAD
    if args.rtscts:
        attr[2] |= termios.CRTSCTS
    else:
        attr[2] &= ~termios.CRTSCTS
    termios.tcsetattr(fd, termios.TCSANOW, attr)
    termios.tcflush(fd, termios.TCIOFLUSH)
    say("%s at %d 8N1, %s" % (args.device, args.baud, "RTS/CTS" if args.rtscts else "no flow control"))
    return fd, None


def read_some(fd, timeout):
    r, _, _ = select.select([fd], [], [], timeout)
    if not r:
        return b""
    try:
        return os.read(fd, 4096)
    except OSError:  # EIO on a pty whose other side is closed for a moment
        time.sleep(0.05)
        return b""


def wait_line(fd, prefix, pending, timeout):
    """Read until a line starting with prefix; return (line, bytes after it)."""
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        while b"\n" in pending:
            line, pending = pending.split(b"\n", 1)
            line = line.strip(b"\r\0")
            if line.startswith(prefix):
                return line.decode("ascii", "replace"), pending
            if line:
                say("ignored from the ST: %r" % line[:60])
        pending += read_some(fd, 0.5)
    return None, pending


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    where = ap.add_mutually_exclusive_group(required=True)
    where.add_argument("--pty")
    where.add_argument("--device")
    ap.add_argument("--baud", type=int, default=19200)
    ap.add_argument("--rtscts", action="store_true")
    ap.add_argument("--send", type=int)
    ap.add_argument("--expect")
    ap.add_argument("--save")
    ap.add_argument("--wait", type=float, default=600)
    ap.add_argument("--idle", type=float, default=15)
    args = ap.parse_args()

    fd, _keep = open_port(args)
    pending = b""

    line, pending = wait_line(fd, b"STLX-READY", pending, args.wait)
    if line is None:
        say("no STLX-READY within %d s" % args.wait)
        return 2
    count = args.send if args.send is not None else int(line.split()[1])
    data = os.urandom(count)
    say("ST is ready for %s bytes; sending %d bytes, crc32 %08x" % (line.split()[1], count, zlib.crc32(data)))
    t0 = time.monotonic()
    view = memoryview(data)
    while view:
        _, w, _ = select.select([], [fd], [], 1.0)
        if w:
            n = os.write(fd, view[:256])
            view = view[n:]
    if args.device:
        termios.tcdrain(fd)
    say("sent %d bytes in %.1f s" % (count, time.monotonic() - t0))

    line, pending = wait_line(fd, b"STLX-DATA", pending, args.wait)
    if line is None:
        say("no STLX-DATA within %d s" % args.wait)
        return 2
    want = int(line.split()[1])
    got = bytearray(pending[:want])
    t0 = last = time.monotonic()
    while len(got) < want and time.monotonic() - last < args.idle:
        chunk = read_some(fd, 0.5)
        if chunk:
            got += chunk[: want - len(got)]
            last = time.monotonic()
    secs = last - t0
    crc = zlib.crc32(bytes(got))
    if args.save:
        with open(args.save, "wb") as f:
            f.write(got)
    status = 0
    if len(got) < want:
        status = 1
    if args.expect:
        with open(args.expect, "rb") as f:
            exp = f.read()
        same = bytes(got) == exp
        say("received %d of %d bytes, crc32 %08x, in %.1f s; expected crc32 %08x: %s"
            % (len(got), want, crc, secs, zlib.crc32(exp), "match" if same else "MISMATCH"))
        if not same:
            status = 1
            first = next((i for i, (a, b) in enumerate(zip(got, exp)) if a != b), min(len(got), len(exp)))
            say("first difference at byte %d" % first)
    else:
        say("received %d of %d bytes, crc32 %08x, in %.1f s" % (len(got), want, crc, secs))
    return status


if __name__ == "__main__":
    sys.exit(main())
