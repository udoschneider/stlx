#!/bin/bash
# The floppy set check: in headless Hatari, EmuTOS boots with disk 1 in
# drive A, UNARJ.TTP (copied off disk 1 into a hard disk folder, as a user
# does) is started with the command line README.TXT gives, the driver answers
# its prompts and swaps the floppy image through the control socket when it
# asks for the next volume, and every extracted file is compared byte for
# byte with the release directory the set was made from.
#
# Usage: tools/floppy-test.sh [options]
#   -f DIR      the floppy set (default: the one stlx-*-floppy under build/dist)
#   -r RELEASE  the release directory (default build/release)
#   -d WORK     work directory (default build/floppy-test): the hard disk
#               folder hd/, the scenario, hatari.log, the last screen
#   -m          boot from the .msa images instead of the .st ones
#   -n VBLS     frame budget (default 60000; a two-disk set takes about 7500
#               at 16 MHz, the budget only ends a run that hangs)
#
# Exit status: 0 every file identical; 1 setup (no set, no release, no
# EmuTOS); 2 the extraction did not run to its end (a prompt not seen, the
# driver timed out: see WORK/hatari.log and WORK/end.png); 3 a file is
# missing or differs.
#
# How it works: the floppy image is given before the hard disk directory,
# because Hatari boots from whichever medium comes last on its command line
# and the autostart (the virtual desktop INF) belongs to the boot drive.
# The program's arguments arrive through the hatari-prg-args breakpoint
# chain as in tools/hatari-ttp-boot.sh. UNARJ's prompts go to the TOS console,
# captured with --conout 2 on stdout, which is block-buffered into the log
# unless Hatari runs under stdbuf -o0; the driver (tools/shell-drive.py)
# matches a prompt on the unfinished last line of the log, answers with one
# key, and swaps the disk with hatari-option --disk-a.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
fdir=
rel=$bld/release
work=$bld/floppy-test
ext=st
vbls=60000
while getopts "f:r:d:mn:h" opt; do
  case $opt in
    f) fdir=$OPTARG ;; r) rel=$OPTARG ;; d) work=$OPTARG ;; m) ext=msa ;; n) vbls=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
if [ -z "$fdir" ]; then
  set -- "$bld"/dist/stlx-*-floppy
  [ $# -eq 1 ] && [ -d "$1" ] || { echo "floppy-test: expected one build/dist/stlx-*-floppy, found: $*; use -f" >&2; exit 1; }
  fdir=$1
fi
fdir=$(cd "$fdir" && pwd) || exit 1
[ -f "$fdir/disk1.$ext" ] && [ -f "$fdir/VERSION.TXT" ] || { echo "floppy-test: no disk1.$ext or VERSION.TXT in $fdir (tools/dist.sh)" >&2; exit 1; }
for f in LINUX.TTP VMLINUX.BIN INSTALL.CPI ROOT.TGZ README.TXT LINUX.CFG INSTALL.CFG NETLINUX.TTP NETLINUX.BIN NETLINUX.CFG; do
  [ -f "$rel/$f" ] || { echo "floppy-test: no $rel/$f" >&2; exit 1; }
done
disks=$(ls "$fdir"/disk[0-9]*.$ext | wc -l)
tos=${EMUTOS:-$here/build/emutos/etos256uk.img}
[ -f "$tos" ] || "$here/tools/fetch-emutos.sh" >/dev/null || exit 1
driver=$here/tools/shell-drive.py

rm -rf "$work" && mkdir -p "$work/hd" "$work/grab" || exit 1
work=$(cd "$work" && pwd)   # Hatari resolves the breakpoint files after a cd of its own
log=$work/hatari.log
: > "$log"
# the user's step: UNARJ.TTP from disk 1 into a folder on the hard disk
mcopy -n -i "$fdir/disk1.st" ::/UNARJ.TTP "$work/hd/UNARJ.TTP" || { echo "floppy-test: no UNARJ.TTP on disk 1" >&2; exit 1; }

args='x -~k -y A:\STLX.ARJ'
printf '%s' "$args" > "$work/args"; printf '\0' >> "$work/args"
cat > "$work/pexec.ini" <<INI
b GemdosOpcode = 0x4B && OsCallParam = 0x0 :once :quiet :trace :file $work/start.ini
b VBL > $((vbls - 3)) :once :file $work/shot.ini
b VBL > $((vbls - 1)) :once :file $work/budget.ini
INI
cat > "$work/start.ini" <<INI
b pc = text :once :trace :quiet :file $work/basepage.ini
INI
cat > "$work/basepage.ini" <<INI
setopt dec
w "basepage+0x80" ${#args}
l $work/args "basepage+0x81"
INI
printf 'screenshot %s\nc\n' "$work/end.png" > "$work/shot.ini"
printf 'r\nc\n' > "$work/budget.ini"

# the scenario: Y to start, then for every further disk the volume prompt,
# the swap and Y; at UNARJ's closing line, quit
{
  echo "wait-log Start searching for files"
  echo "key y"
  for i in $(seq 2 $disks); do
    echo "wait-log Continue with next volume"
    echo "hatari --disk-a $fdir/disk$i.$ext"
    echo "key y"
  done
  echo "wait-log Time used"
  echo "quit"
} > "$work/scenario"

echo "== $disks disks (.$ext), EmuTOS, UNARJ.TTP $args"
STLX_DRIVE=$work/scenario python3 "$driver" "$work/ctl.sock" "$log" "$work/end-screen.png" "$work/grab" &
driver_pid=$!
for _ in $(seq 50); do [ -S "$work/ctl.sock" ] && break; sleep 0.1; done
[ -S "$work/ctl.sock" ] || { echo "floppy-test: the driver did not open its socket" >&2; exit 1; }
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy \
  stdbuf -o0 hatari --machine megaste --cpuclock 16 --memsize 4 --monitor mono --tos "$tos" \
    --disk-a "$fdir/disk1.$ext" --protect-floppy on --harddrive "$work/hd" --auto 'C:\UNARJ.TTP' --conout 2 \
    --fast-forward on --statusbar off --confirm-quit off --run-vbls "$vbls" --parse "$work/pexec.ini" \
    --control-socket "$work/ctl.sock" --screenshot-dir "$work/grab" ${HATARI_OPTS:-} >> "$log" 2>&1 </dev/null
wait "$driver_pid"; driver_status=$?
grep -E "^Extracting|^<STLX|^shell-drive:|^Processing|Time used|Drive not ready|rror" "$log" | sed 's/\.\{3,\}/.../'
if [ $driver_status -ne 0 ] || ! grep -q "^shell-drive: quit" "$log"; then
  echo "floppy-test: the extraction did not run to its end (driver exit $driver_status); see $log" >&2
  exit 2
fi

code=0
for f in LINUX.TTP VMLINUX.BIN INSTALL.CPI ROOT.TGZ README.TXT LINUX.CFG INSTALL.CFG NETLINUX.TTP NETLINUX.BIN NETLINUX.CFG VERSION.TXT; do
  want=$rel/$f; [ "$f" = VERSION.TXT ] && want=$fdir/VERSION.TXT
  if [ ! -f "$work/hd/STLX/$f" ]; then echo "   $f: missing"; code=3
  elif ! cmp -s "$work/hd/STLX/$f" "$want"; then echo "   $f: differs"; code=3
  else echo "   $f: identical ($(stat -c %s "$want") bytes)"; fi
done
[ $code -eq 0 ] && echo "== passed: $disks disks extracted in Hatari, every file identical ($(tr -d '\r' < "$fdir/VERSION.TXT"))"
exit $code
