#!/usr/bin/env python3
"""Log in over the ST's modem port from the host side of a pty, and check the shell.

Usage: serial-login.py --pty LINK [--wait S]

Makes a pty, symlinks its slave at LINK for hatari --rs232-in/--rs232-out,
then: waits for getty's "login:" prompt, sends "root", waits for the shell
prompt ("/root # ": hush's default in root's home), runs "stty" and expects "speed 19200
baud", runs "echo ok-$((6*7))" and expects "ok-42", then "poweroff". Every
step prints one "serial-login:" line; the whole conversation goes to
stdout as "serial-login: <" lines too. Exit status: 0 all steps passed, 1 a
step timed out (named in the last line), 2 setup error.
"""
import argparse
import os
import select
import sys
import time
import tty


def say(msg):
    print("serial-login: " + msg, flush=True)


class Line:
    def __init__(self, fd):
        self.fd = fd
        self.buf = b""
        self.seen = b""

    def read(self, timeout):
        r, _, _ = select.select([self.fd], [], [], timeout)
        if not r:
            return
        try:
            data = os.read(self.fd, 4096)
        except OSError:
            time.sleep(0.05)
            return
        self.buf += data
        self.seen += data
        while b"\n" in self.seen:
            line, self.seen = self.seen.split(b"\n", 1)
            say("< " + line.decode("latin-1").rstrip("\r"))

    def expect(self, text, timeout):
        """Wait until text appears in what came since the last expect."""
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            i = self.buf.find(text)
            if i >= 0:
                self.buf = self.buf[i + len(text):]
                return True
            self.read(0.5)
        return False

    def send(self, text):
        say("> " + text)
        os.write(self.fd, text.encode() + b"\r")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--pty", required=True)
    ap.add_argument("--wait", type=float, default=600)
    args = ap.parse_args()

    master, slave = os.openpty()
    tty.setraw(slave)
    try:
        os.unlink(args.pty)
    except FileNotFoundError:
        pass
    os.symlink(os.ttyname(slave), args.pty)
    say("pty %s -> %s" % (args.pty, os.ttyname(slave)))
    line = Line(master)

    steps = [
        (None, b"login:", args.wait, "getty's login prompt"),
        ("root", b"/root # ", 60, "the shell prompt after logging in as root"),
        ("stty", b"speed 19200 baud", 60, "stty reporting 19200"),
        ("echo ok-$((6*7))", b"ok-42", 60, "a command's output"),
    ]
    for send, want, timeout, what in steps:
        if send is not None:
            line.send(send)
        if not line.expect(want, timeout):
            say("timeout waiting for %s (%r); unmatched: %r" % (what, want.decode(), line.buf[-200:]))
            return 1
        say("ok: %s" % what)
    line.expect(b" # ", 30)
    line.send("poweroff")
    end = time.monotonic() + 10
    while time.monotonic() < end:
        line.read(0.5)
    say("passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
