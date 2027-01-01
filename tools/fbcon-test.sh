#!/bin/bash
# The console check: boot the kernel with the framebuffer console in headless
# Hatari, type on the ST keyboard through Hatari's control socket, and verify
# the screen and the keyboard from a screenshot and the log.
#
# Usage: tools/fbcon-test.sh [options]
#   -d DIR    work directory (default build/fbcon-test): coninit.cpio, the
#             boot directories, logs and screenshots of every run
#   -o OPTS   loader options for the Mega STE runs (default "cpu=16 cache=on";
#             EmuTOS leaves the Mega STE at 8 MHz, so this is what makes the
#             16 MHz configuration a 16 MHz one)
#   -q        quick: the 16 MHz console run only
#
# Runs, in order (each is a tools/hatari-ttp-boot.sh run; the kernel comes
# from build/kbuild-st, coninit from build/userland):
#   1. Mega STE 16 MHz, "console=tty0 console=nfcon": tools/fbcon-drive.py
#      presses a mouse button (must produce nothing), types "hello stlx" and
#      Enter, waits for coninit to report the line, takes a screenshot, types
#      a second line on which coninit powers off. The log must hold
#      'read "hello stlx"'; the screenshot, decoded with tools/screen-text.py
#      (the kernel's own 8x16 glyphs, no OCR), must show a kernel log line
#      ("atarist_kbd: IKBD keyboard"), coninit's prompt and the typed text.
#   2. The same on the stock ST at 8 MHz (-m st -c 8).
#   3. Without console=tty0: a screenshot taken when the kernel reaches
#      trap_init (a pc breakpoint from System.map) must show the early marker,
#      the top 16 scan lines of the TOS screen inverted (tools/screen-text.py -b).
#   4. Without console=tty0, the same interactive run as 1: the screenshot must
#      NOT show the kernel line (coninit's own text does appear, fbcon shows
#      the VT whatever console= says), so the check of run 1 is known to
#      discriminate.
#
# Exit status: 0 all passed; 1 run 1 failed (the log tail says how: no echo of
# the line, the wrong line, a panic); 2 setup; 3 run 1's screenshot check
# failed; 4 run 2 failed (boot or screenshot); 5 the marker bar is missing in
# run 3; 6 run 4's screenshot showed the kernel line, the check does not
# discriminate; 7 the mouse button produced a character (run 1's line came
# back changed). A kernel panic in any run is that run's failure code.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
dir=$bld/fbcon-test
opts="cpu=16 cache=on"
quick=
while getopts "d:o:qh" opt; do
  case $opt in
    d) dir=$OPTARG ;; o) opts=$OPTARG ;; q) quick=1 ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done

kernel=$bld/kbuild-st/vmlinux.bin
coninit=$bld/userland/coninit
sysmap=$bld/kbuild-st/System.map
for f in "$kernel" "$coninit" "$sysmap" "$bld/loader/LINUX.TTP"; do
  [ -f "$f" ] || { echo "missing $f (tools/kbuild.sh, tools/ttpbuild.sh, tools/userbuild.sh)" >&2; exit 2; }
done
command -v cpio >/dev/null || { echo "cpio not found" >&2; exit 2; }
mkdir -p "$dir/rd" || exit 2
cp "$coninit" "$dir/rd/coninit" && (cd "$dir/rd" && echo coninit | cpio -o -H newc --quiet > ../coninit.cpio) || exit 2

boot=$here/tools/hatari-ttp-boot.sh
text=$here/tools/screen-text.py
line='hello stlx'
console="console=tty0 console=nfcon debug=nfcon rdinit=/coninit"
noconsole="console=nfcon debug=nfcon rdinit=/coninit"
expect=(-e "atarist_kbd: IKBD keyboard" -e "console test, type a line" -e "$line")

interactive() { # name, then hatari-ttp-boot options, then -- cmdline
  local name=$1; shift
  "$boot" -d "$dir/boot-$name" -K "$here/tools/fbcon-drive.py" -i "$dir/coninit.cpio" \
    -s "$dir/$name.png" -n 8000 -l "$dir/$name.log" "$@" > "$dir/$name.out" 2>&1
}
tail_log() { grep -v "^WARN : Bus Error reading" "$dir/$1.log" | tail -n 15 >&2; }

echo "== 1. Mega STE, $opts, $console"
interactive k16 -o "$opts" -e "stlx coninit: read \"$line\"" -- $console
status=$?
grep -h "coninit: read\|coninit: timeout\|lost to an ACIA\|Kernel panic" "$dir/k16.log" | head -3
if [ "$status" -ne 0 ]; then
  if grep -q "coninit: read \"" "$dir/k16.log" && ! grep -qF "coninit: read \"$line\"" "$dir/k16.log"; then
    echo "the line came back changed; the mouse button or a lost byte" >&2; tail_log k16; exit 7
  fi
  echo "run 1 failed (hatari-ttp-boot exit $status)" >&2; tail_log k16; exit 1
fi
python3 -I "$text" -q "${expect[@]}" "$dir/k16.png" || { echo "run 1: the screenshot check failed" >&2; python3 -I "$text" "$dir/k16.png" | tail -n 8 >&2; exit 3; }
[ -z "$quick" ] || { echo "== quick run passed"; exit 0; }

echo "== 2. stock ST, 8 MHz, $console"
interactive kst -m st -c 8 -e "stlx coninit: read \"$line\"" -- $console
status=$?
grep -h "coninit: read\|coninit: timeout\|lost to an ACIA\|Kernel panic" "$dir/kst.log" | head -3
[ "$status" -eq 0 ] || { echo "run 2 failed (hatari-ttp-boot exit $status)" >&2; tail_log kst; exit 4; }
python3 -I "$text" -q "${expect[@]}" "$dir/kst.png" || { echo "run 2: the screenshot check failed" >&2; exit 4; }

echo "== 3. the early marker: screenshot at trap_init, $noconsole"
addr=$(awk '$3=="trap_init"{print $1}' "$sysmap")
[ -n "$addr" ] || { echo "trap_init not in $sysmap" >&2; exit 2; }
"$boot" -d "$dir/boot-bar" -i "$dir/coninit.cpio" -s "$dir/bar.png" -S "pc = \$$addr" -n 1500 -o "$opts" \
  -l "$dir/bar.log" -- $noconsole > "$dir/bar.out" 2>&1
status=$?
[ "$status" -eq 0 ] || { echo "run 3 failed (hatari-ttp-boot exit $status)" >&2; tail_log bar; exit 5; }
python3 -I "$text" -b "$dir/bar.png" || exit 5

echo "== 4. the negative: $noconsole, the kernel line must not be on the screen"
interactive neg -o "$opts" -e "stlx coninit: read \"$line\"" -- $noconsole
status=$?
[ "$status" -eq 0 ] || { echo "run 4 failed to boot and type (hatari-ttp-boot exit $status)" >&2; tail_log neg; exit 6; }
if python3 -I "$text" -q -e "atarist_kbd: IKBD keyboard" "$dir/neg.png"; then
  echo "run 4: the kernel line is on the screen without console=tty0" >&2; exit 6
fi
echo "== all passed"
