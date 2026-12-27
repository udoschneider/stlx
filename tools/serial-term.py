#!/usr/bin/env python3
"""A terminal on the ST's modem port in Hatari: a pty whose slave Hatari opens.

Usage: tools/serial-term.py [LINK]          (default /tmp/stlx-serial)

Creates a pty, symlinks its slave at LINK and connects this terminal to the
master: what you type goes to the ST's ttyS0, what the ST sends appears
here. Start it first, then Hatari with

    hatari ... --rs232-in LINK --rs232-out LINK

(Hatari opens the path at start-up, so it must exist by then). Ctrl-]
quits; the link is removed. Python standard library only, Linux and macOS.
No baud rate to set: Hatari passes bytes, not timing.
"""
import os
import select
import sys
import termios
import tty

QUIT = b"\x1d"  # Ctrl-]


def main():
    link = sys.argv[1] if len(sys.argv) > 1 else "/tmp/stlx-serial"
    master, slave = os.openpty()
    tty.setraw(slave)
    try:
        os.unlink(link)
    except FileNotFoundError:
        pass
    os.symlink(os.ttyname(slave), link)
    print("serial-term: %s -> %s; start Hatari with --rs232-in %s --rs232-out %s"
          % (link, os.ttyname(slave), link, link))
    print("serial-term: Ctrl-] quits", flush=True)

    stdin = sys.stdin.fileno()
    saved = termios.tcgetattr(stdin) if os.isatty(stdin) else None
    try:
        if saved:
            tty.setraw(stdin)
        while True:
            r, _, _ = select.select([stdin, master], [], [])
            if master in r:
                try:
                    data = os.read(master, 4096)
                except OSError:  # Hatari closed its end for a moment
                    data = b""
                if data:
                    os.write(sys.stdout.fileno(), data)
            if stdin in r:
                data = os.read(stdin, 1024)
                if not data or QUIT in data:
                    break
                os.write(master, data)
    finally:
        if saved:
            termios.tcsetattr(stdin, termios.TCSADRAIN, saved)
        try:
            os.unlink(link)
        except FileNotFoundError:
            pass
        print("\r\nserial-term: closed")


if __name__ == "__main__":
    main()
