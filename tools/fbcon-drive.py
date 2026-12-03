#!/usr/bin/env python3
"""Drive the console test from Hatari's control socket: type on the ST
keyboard, take the screenshot, let coninit power off.

Usage: tools/fbcon-drive.py SOCKET LOG SHOT [GRABDIR] [TEXT]
  SOCKET   Unix socket path; this script listens on it and Hatari connects
           (hatari --control-socket SOCKET), so it must start before Hatari
  LOG      Hatari's log file (stdout and stderr), which this script follows
           for coninit's lines and appends its own "fbcon-drive:" lines to
  SHOT     where to put the screenshot PNG
  GRABDIR  Hatari's --screenshot-dir, where it writes grab*.png (default: the
           directory of SHOT; give each run its own, or runs steal each
           other's shots)
  TEXT     the line to type (default "hello stlx")

The scenario, each step waited for in the log with a timeout:
  1. coninit prints "console test, type a line";
  2. a right mouse button press and release are injected: the keyboard
     driver switched the mouse and the joysticks off, so no byte may reach
     the console from them (the typed line would otherwise come back changed);
  3. TEXT and Enter are typed as key events, which Hatari feeds through its
     IKBD and ACIA emulation, so the kernel's interrupt path is exercised;
     each key is pressed, held for a moment and released, as a hand does it
     (Hatari's own "keypress" releases within 1.3 ms, and the ACIA buffers
     one byte: a kernel that keeps interrupts off for a few ms, as this one
     does in its tick and in a context switch, would then lose the release);
  4. coninit reports the line it read; the screenshot is triggered over the
     socket ("hatari-shortcut screenshot") and moved to SHOT;
  5. a second line is typed, on which coninit powers off and Hatari exits.

Exit status: 0 when every step happened; 1 when a step timed out (the log
says which); 2 on usage or socket errors. tools/fbcon-test.sh evaluates the
log and the screenshot itself; this script only drives.
"""
import glob
import os
import shutil
import socket
import sys
import time

WAIT_S = 90.0		# wall clock; Hatari runs fast-forward

# ST scancodes for the keys hatari-event does not take as ASCII
SCANCODE = {" ": 57, "\n": 28}
HOLD_S = 0.05		# between press and release, in machine time: fast-forward is switched
			# off while typing, so the wall clock is the machine's clock; Hatari polls
			# its socket on a host timer, so at fast-forward a hold of any length
			# would stretch past the 250 ms after which the kernel repeats a held key


class Log:
    def __init__(self, path):
        self.path = path
        self.pos = 0

    def wait(self, text, timeout=WAIT_S):
        """Wait until a line containing text appears after the current position."""
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            with open(self.path, "rb") as f:
                f.seek(self.pos)
                data = f.read()
            if data:
                lines = data.split(b"\n")
                # keep an unterminated last line for the next read
                self.pos += len(data) - len(lines[-1])
                for line in lines[:-1]:
                    if text.encode() in line:
                        return True
            time.sleep(0.05)
        return False

    def say(self, msg):
        with open(self.path, "a") as f:
            f.write("fbcon-drive: %s\n" % msg)


def main(argv):
    if len(argv) < 4:
        print(__doc__, file=sys.stderr)
        return 2
    sock_path, log_path, shot = argv[1:4]
    grab_dir = argv[4] if len(argv) > 4 else os.path.dirname(os.path.abspath(shot))
    text = argv[5] if len(argv) > 5 else "hello stlx"
    log = Log(log_path)

    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        srv.bind(sock_path)
    except OSError as e:
        print("fbcon-drive: cannot bind %s: %s" % (sock_path, e), file=sys.stderr)
        return 2
    srv.listen(1)
    srv.settimeout(WAIT_S)
    try:
        conn, _ = srv.accept()
    except socket.timeout:
        log.say("Hatari did not connect to the control socket")
        return 1
    log.say("Hatari connected")

    def send(cmd):
        conn.sendall((cmd + "\n").encode())
        time.sleep(0.05)

    def type_text(s):
        for ch in s:
            key = str(SCANCODE[ch]) if ch in SCANCODE else ch
            send("hatari-event keydown %s" % key)
            time.sleep(HOLD_S)
            send("hatari-event keyup %s" % key)

    if not log.wait("stlx coninit: console test"):
        log.say("timeout waiting for coninit's prompt")
        return 1
    # the negative: mouse buttons must not produce a character
    send("hatari-event rightdown")
    send("hatari-event rightup")
    log.say("mouse button pressed and released")
    send("hatari-option --fast-forward off")
    type_text(text + "\n")
    send("hatari-option --fast-forward on")
    log.say("typed \"%s\" and Enter" % text)
    if not log.wait("stlx coninit: read "):
        log.say("timeout waiting for coninit to report the line")
        return 1
    # let the VT finish drawing coninit's own echo line before the shot
    time.sleep(0.3)
    for old in glob.glob(os.path.join(grab_dir, "grab*.png")):
        os.remove(old)
    send("hatari-shortcut screenshot")
    if not log.wait("screen dump saved to", 30):
        log.say("timeout waiting for the screenshot")
        return 1
    grabs = sorted(glob.glob(os.path.join(grab_dir, "grab*.png")))
    if not grabs:
        log.say("no grab*.png in %s" % grab_dir)
        return 1
    shutil.move(grabs[-1], shot)
    log.say("screenshot at %s" % shot)
    send("hatari-option --fast-forward off")
    type_text("done\n")
    send("hatari-option --fast-forward on")
    log.say("typed the second line")
    if not log.wait("powering off", 30):
        log.say("timeout waiting for coninit to power off")
        return 1
    conn.close()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
