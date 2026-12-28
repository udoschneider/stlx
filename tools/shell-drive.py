#!/usr/bin/env python3
"""Drive a shell session on the ST console from Hatari's control socket: type
commands on the ST keyboard, watch the screen for their output, keep the
screenshots.

Usage: tools/shell-drive.py SOCKET LOG SHOT [GRABDIR]
  SOCKET   Unix socket path; this script listens on it and Hatari connects
           (hatari --control-socket SOCKET), so it must start before Hatari
  LOG      Hatari's log file (stdout and stderr), which this script follows
           for the kernel's and init's lines and appends "shell-drive:" lines to
  SHOT     where the last screenshot goes; the named ones ("shot NAME") go
           next to it as NAME.png
  GRABDIR  Hatari's --screenshot-dir, where it writes grab*.png (default: the
           directory of SHOT; give each run its own, or runs steal each
           other's shots)
STLX_DRIVE_KEEP, if set, names a directory where every polled screenshot is
kept as pollNNN.png, for looking at a run that did not do what was expected.
The scenario comes from the file named by the STLX_DRIVE environment variable
(tools/hatari-ttp-boot.sh -K passes only the four arguments above), one step
per line:
  wait-log TEXT          wait until a log line contains TEXT
  type TEXT              type TEXT and Enter on the ST keyboard
  key CHAR               press one key, no Enter (a [YNQA]-style prompt)
  keys TEXT              type TEXT without Enter; <Tab>, <Enter>, <Backspace>,
                         <Up>, <Down>, <Left> and <Right> are those keys
  vt N                   Alt+F<N>: switch the console to virtual terminal N
  wait-screen TEXT       take screenshots until one shows TEXT (decoded with
                         tools/screen-text.py, the kernel's own glyphs)
  shot NAME              keep the last screenshot as NAME.png next to SHOT
  hatari OPTIONS         change Hatari options at run time (hatari-option
                         OPTIONS), e.g. "--disk-a next.st" to swap the floppy
  quit                   end the emulation (hatari-shortcut quit)
  sleep SECONDS          wall-clock pause (the machine runs fast-forward)
  mark TEXT              write "shell-drive: TEXT" to the log, with the time
A step that does not happen within 240 seconds (STLX_DRIVE_WAIT changes that)
ends the run with exit 1 and a log line naming the step.

Keys are pressed, held and released as a hand does it (tools/fbcon-drive.py
explains why: Hatari's own keypress releases within 1.3 ms, inside the
kernel's tick), with fast-forward switched off while typing. The shell's
output goes to the screen only, so the screen is polled, not the log.

Exit status: 0 when every step happened; 1 when a step timed out; 2 on usage
or socket errors. tools/shell-test.sh evaluates the screenshots and the log.
"""
import glob
import os
import re
import shutil
import socket
import subprocess
import sys
import time

# wall clock; a boot at 8 MHz with the initramfs takes a while
WAIT_S = float(os.environ.get("STLX_DRIVE_WAIT", "240"))
HOLD_S = 0.05
# ST scancodes (the keyboard is physical positions; the kernel's keymap is
# the US one), every key sent as a scancode: Hatari maps a bare character
# through the host keyboard layout, which this must not depend on
SCANCODE = {}
for i, ch in enumerate("1234567890-="):
    SCANCODE[ch] = 2 + i
for i, ch in enumerate("qwertyuiop[]"):
    SCANCODE[ch] = 16 + i
SCANCODE["\n"] = 28
for i, ch in enumerate("asdfghjkl;'`"):
    SCANCODE[ch] = 30 + i
SCANCODE["\\"] = 43
for i, ch in enumerate("zxcvbnm,./"):
    SCANCODE[ch] = 44 + i
SCANCODE[" "] = 57
NAMED = {"<Tab>": 15, "<Enter>": 28, "<Backspace>": 14, "<Up>": 72, "<Down>": 80, "<Left>": 75, "<Right>": 77}
SCANCODE.update(NAMED)
SHIFT = 42
# characters typed as Shift plus the US key that carries them
US_SHIFTED = dict(zip("!@#$%^&*()_+{}|:\"<>?~", "1234567890-=[]\\;'," + "./`"))
HERE = os.path.dirname(os.path.abspath(__file__))


class Log:
    def __init__(self, path):
        self.path = path
        self.pos = 0

    def wait(self, text, timeout=WAIT_S):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            with open(self.path, "rb") as f:
                f.seek(self.pos)
                data = f.read()
            if data:
                # a prompt is a line without its newline yet, so the
                # unfinished last line is searched too and consumed on a
                # match; otherwise only the complete lines are consumed
                at = data.find(text.encode())
                if at >= 0:
                    nl = data.find(b"\n", at)
                    self.pos += len(data) if nl < 0 else nl + 1
                    return True
                self.pos += len(data) - len(data.split(b"\n")[-1])
            time.sleep(0.05)
        return False

    def say(self, msg):
        with open(self.path, "a") as f:
            f.write("shell-drive: %s\n" % msg)


class Hatari:
    def __init__(self, conn, log, grab_dir):
        self.conn = conn
        self.log = log
        self.grab_dir = grab_dir

    def send(self, cmd):
        self.conn.sendall((cmd + "\n").encode())
        time.sleep(0.05)

    def key(self, ch):
        shift = False
        if ch in US_SHIFTED:
            ch, shift = US_SHIFTED[ch], True
        elif ch.isalpha() and ch.isupper():
            ch, shift = ch.lower(), True
        # a one-character event ("2") is a character to Hatari and a
        # longer one a number parsed with base 0, so "08" is bad octal and
        # drops the key: scancodes below 10 go as hex
        code = SCANCODE[ch]
        code = "%d" % code if code >= 10 else "0x%02x" % code
        if shift:
            self.send("hatari-event keydown %d" % SHIFT)
        self.send("hatari-event keydown %s" % code)
        time.sleep(HOLD_S)
        self.send("hatari-event keyup %s" % code)
        if shift:
            self.send("hatari-event keyup %d" % SHIFT)

    def type_line(self, s):
        self.send("hatari-option --fast-forward off")
        for ch in s + "\n":
            self.key(ch)
        self.send("hatari-option --fast-forward on")

    def screenshot(self):
        """Take one screenshot and return its path in grab_dir, or None.

        The PNG is awaited as a file, not as Hatari's "screen dump saved"
        line: Hatari's stdout is block-buffered into the log file, so that
        line can arrive seconds later, after the next one.
        """
        for old in glob.glob(os.path.join(self.grab_dir, "grab*.png")):
            os.remove(old)
        self.send("hatari-shortcut screenshot")
        end = time.monotonic() + 30
        while time.monotonic() < end:
            grabs = sorted(glob.glob(os.path.join(self.grab_dir, "grab*.png")))
            if grabs:
                size = os.path.getsize(grabs[-1])
                time.sleep(0.1)
                if size and os.path.getsize(grabs[-1]) == size:
                    return grabs[-1]
            time.sleep(0.1)
        return None


def screen_has(png, text):
    r = subprocess.run([sys.executable, "-I", os.path.join(HERE, "screen-text.py"), "-q", "-e", text, png],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return r.returncode == 0


def main(argv):
    if len(argv) < 4:
        print(__doc__, file=sys.stderr)
        return 2
    sock_path, log_path, shot = argv[1:4]
    grab_dir = argv[4] if len(argv) > 4 else os.path.dirname(os.path.abspath(shot))
    scenario = os.environ.get("STLX_DRIVE")
    if not scenario or not os.path.isfile(scenario):
        print("shell-drive: STLX_DRIVE must name the scenario file", file=sys.stderr)
        return 2
    steps = [l.split(None, 1) for l in open(scenario) if l.strip() and not l.startswith("#")]
    keep = os.environ.get("STLX_DRIVE_KEEP")	# a directory: keep every polled screenshot there
    if keep:
        os.makedirs(keep, exist_ok=True)
    log = Log(log_path)

    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        srv.bind(sock_path)
    except OSError as e:
        print("shell-drive: cannot bind %s: %s" % (sock_path, e), file=sys.stderr)
        return 2
    srv.listen(1)
    srv.settimeout(WAIT_S)
    try:
        conn, _ = srv.accept()
    except socket.timeout:
        log.say("Hatari did not connect to the control socket")
        return 1
    log.say("Hatari connected")
    h = Hatari(conn, log, grab_dir)
    last = None
    t0 = time.monotonic()
    for step in steps:
        op, arg = step[0], (step[1].rstrip("\n") if len(step) > 1 else "")
        if op == "wait-log":
            if not log.wait(arg):
                log.say("timeout waiting for \"%s\" in the log" % arg)
                return 1
        elif op == "type":
            h.type_line(arg)
            log.say("typed \"%s\"" % arg)
        elif op == "wait-screen":
            end = time.monotonic() + WAIT_S
            found = False
            polls = 0
            while time.monotonic() < end:
                time.sleep(0.5)
                png = h.screenshot()
                if png is None:
                    log.say("no screenshot came back")
                    return 1
                polls += 1
                if keep:
                    shutil.copy(png, os.path.join(keep, "poll%03d.png" % polls))
                if screen_has(png, arg):
                    found = True
                    last = png
                    break
                if polls % 10 == 0:
                    log.say("still waiting for \"%s\" (%d screenshots)" % (arg, polls))
            if not found:
                log.say("timeout waiting for \"%s\" on the screen" % arg)
                if png:
                    shutil.move(png, shot)
                return 1
            log.say("on the screen: \"%s\"" % arg)
        elif op == "shot":
            if last is None:
                last = h.screenshot()
            if last is None:
                log.say("no screenshot to keep as %s" % arg)
                return 1
            dest = os.path.join(os.path.dirname(os.path.abspath(shot)), arg + ".png")
            shutil.copy(last, dest)
            log.say("screenshot %s" % dest)
        elif op == "key":
            h.send("hatari-option --fast-forward off")
            h.key(arg)
            h.send("hatari-option --fast-forward on")
            log.say("pressed \"%s\"" % arg)
        elif op == "keys":
            h.send("hatari-option --fast-forward off")
            for k in re.findall("|".join(NAMED) + "|.", arg):
                h.key(k)
            h.send("hatari-option --fast-forward on")
            log.say("typed the keys \"%s\"" % arg)
        elif op == "vt":
            h.send("hatari-option --fast-forward off")
            h.send("hatari-event keydown 56")		# Alt
            h.send("hatari-event keydown %d" % (58 + int(arg)))	# F1 is 59
            time.sleep(HOLD_S)
            h.send("hatari-event keyup %d" % (58 + int(arg)))
            h.send("hatari-event keyup 56")
            h.send("hatari-option --fast-forward on")
            log.say("Alt+F%s" % arg)
        elif op == "hatari":
            h.send("hatari-option " + arg)
            log.say("hatari-option %s" % arg)
        elif op == "quit":
            h.send("hatari-shortcut quit")
            log.say("quit")
        elif op == "sleep":
            time.sleep(float(arg))
        elif op == "mark":
            log.say("%s (+%.1f s wall)" % (arg, time.monotonic() - t0))
        else:
            log.say("unknown step %s" % op)
            return 2
    if last:
        shutil.move(last, shot)
    conn.close()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
