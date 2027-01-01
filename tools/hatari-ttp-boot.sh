#!/bin/bash
# Boot the Atari ST kernel through LINUX.TTP in headless Hatari and check
# that the kernel came up with the command line it was given.
#
# Usage: tools/hatari-ttp-boot.sh [options] [-- <kernel command line>]
#   -k FILE   kernel binary (default build/kbuild-st/vmlinux.bin)
#   -t FILE   the loader (default build/loader/LINUX.TTP)
#   -i FILE   initramfs cpio handed over as initrd= (default: none)
#   -d DIR    boot directory, filled with LINUX.TTP, VMLINUX.BIN and
#             INITRD.CPI and exposed as drive C (default build/boot)
#   -A        boot from an ACSI image instead: DIR.img, an Atari-partitioned
#             image with one FAT partition made from DIR by atari-hd-image,
#             plus an EMUDESK.INF whose autostart line starts the loader
#   -I IMAGE  boot from this prepared ACSI image (tools/mkacsi-image.sh),
#             which already holds LINUX.TTP, VMLINUX.BIN and the EMUDESK.INF
#             autostart; nothing is copied into it, so two runs against the
#             same image see each other's writes; with -i, the initrd's
#             base name is what the loader is told to load from the image
#   -R        require the root filesystem to mount: exit 6 unless the kernel
#             printed "VFS: Mounted root"
#   -e TEXT   require TEXT in the log (a line from init, say): exit 7 if absent
#   -o OPTS   loader options placed before "--" (e.g. "cpu=16 cache=on")
#   -C        start the loader with an empty parameter line, so that it
#             reads LINUX.CFG from its folder (-i, -o and the command line
#             after "--" are then not given to it; the command line is
#             still what the kernel is expected to print, see below)
#   -P WORD   start the loader with WORD as its whole parameter line, the
#             name of a config file it reads instead of LINUX.CFG (as with
#             -C, -i, -o and the command line are not given to it)
#   -F FILE   copy FILE into the boot directory as LINUX.CFG (not with -I)
#   -Q        the kernel's console is the screen, not NatFeats: judge the
#             run by the loader's jump line and, with -K, the driver's exit
#             status, instead of by the kernel's lines in the log
#   -x TEXT   expect the loader to refuse: exit 0 when it prints TEXT and
#             no kernel banner follows
#   -n VBLS   give up after this many frames (default 4000; mono is 71 Hz)
#   -s FILE   PNG screenshot of the ST screen two frames before the budget ends
#             (with -K: taken by the driver, whenever it asks for it)
#   -S COND   with -s and without -K: take the screenshot when the debugger
#             condition COND first holds instead of at the frame budget, e.g.
#             '(\$3f8000).l = \$ffffffff' for the moment the kernel inverts
#             the top of the TOS screen (the early marker bar)
#   -K PROG   run PROG alongside Hatari as the driver of an interactive run:
#             PROG SOCKET LOG SHOT WORKDIR is started first and listens on
#             SOCKET, Hatari connects to it (--control-socket) and takes key
#             events and shortcuts from it; Hatari's screenshots land in
#             WORKDIR for PROG to move to SHOT; tools/fbcon-drive.py is the
#             one driver
#   -l FILE   keep the full Hatari log here (default: temp file, shown on failure)
#   -m MACH   Hatari machine (default megaste), -c CLOCK (16), -r RAM MB (4)
# The kernel command line defaults to "console=nfcon debug=nfcon".
# HATARI_OPTS in the environment adds options to the hatari command line,
# e.g. HATARI_OPTS="--trace scsi_cmd" to see every ACSI command.
#
# Exit status: 0 the banner and "Kernel command line: <given line>" appeared
# (or, with -x, the loader refused as expected); 1 no banner within the
# budget; 2 usage or setup error; 3 the kernel panicked after the banner;
# 4 the banner appeared but the command line the kernel printed is not the
# one given; 5 the loader printed an error instead of booting (or, with -x,
# did not refuse); 6 (-R) the root filesystem did not mount; 7 (-e) TEXT was
# not in the log.
#
# Booting from a root partition: the kernel's built-in initramfs has an /init
# that powers off, and a present /init makes the kernel skip mounting root=.
# Pass "rdinit=/none" (a path that does not exist) with root= so the kernel
# ignores the initramfs and mounts the partition; it prints one line that it
# ignored the rdinit= and carries on.
#
# How it works: from the GEMDOS drive, Hatari autostarts C:\LINUX.TTP
# through a virtual desktop INF file (--auto); from the ACSI image, where
# Hatari's GEMDOS emulation is off and EmuTOS reads the partition with its
# own ACSI driver, the image carries a real EMUDESK.INF with the same
# autostart line. TOS starts the program with an empty command line, so, as
# hatari-prg-args does, a chain of debugger breakpoints waits for the Pexec
# and writes the arguments into the program's basepage (126 characters at
# most). The TOS console goes to stdout (--conout 2), the kernel's NatFeats
# console to stderr; both land in the log. When /init powers off, Hatari
# exits.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
kernel=$bld/kbuild-st/vmlinux.bin
ttp=$bld/loader/LINUX.TTP
initrd=
dir=$bld/boot
acsi=
image=
require_root=
expect_text=
opts=
expect=
vbls=4000
shot=
log=
driver= shotcond=
emptyline= cfgfile= screen_only= paramword=
machine=megaste clock=16 ram=4
while getopts "k:t:i:d:AI:Re:o:x:n:s:l:m:c:r:K:S:CF:P:Qh" opt; do
  case $opt in
    k) kernel=$OPTARG ;; t) ttp=$OPTARG ;; i) initrd=$OPTARG ;; d) dir=$OPTARG ;;
    C) emptyline=1 ;; F) cfgfile=$OPTARG ;; Q) screen_only=1 ;; P) paramword=$OPTARG ;;
    A) acsi=1 ;; I) image=$OPTARG ;; R) require_root=1 ;; e) expect_text=$OPTARG ;;
    o) opts=$OPTARG ;; x) expect=$OPTARG ;; n) vbls=$OPTARG ;;
    s) shot=$OPTARG ;; l) log=$OPTARG ;; m) machine=$OPTARG ;; c) clock=$OPTARG ;;
    r) ram=$OPTARG ;; K) driver=$OPTARG ;; S) shotcond=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
shift $((OPTIND - 1))
cmdline=${*:-console=nfcon debug=nfcon}

if [ -z "$image" ]; then
  [ -f "$kernel" ] || { echo "no kernel at $kernel (run tools/kbuild.sh)" >&2; exit 2; }
  [ -f "$ttp" ] || { echo "no loader at $ttp (run tools/ttpbuild.sh)" >&2; exit 2; }
  [ -z "$initrd" ] || [ -f "$initrd" ] || { echo "no initrd at $initrd" >&2; exit 2; }
else
  [ -f "$image" ] || { echo "no ACSI image at $image (run tools/mkacsi-image.sh)" >&2; exit 2; }
fi
tos=${EMUTOS:-$here/build/emutos/etos256uk.img}
[ -f "$tos" ] || "$here/tools/fetch-emutos.sh" >/dev/null || exit 2

args="kernel=VMLINUX.BIN"
if [ -z "$image" ]; then
  # the boot directory: what a user would copy onto a TOS medium
  mkdir -p "$dir" || exit 2
  cp -f "$ttp" "$dir/LINUX.TTP" && cp -f "$kernel" "$dir/VMLINUX.BIN" || exit 2
  rm -f "$dir/INITRD.CPI" "$dir/LINUX.CFG"
  [ -z "$cfgfile" ] || cp -f "$cfgfile" "$dir/LINUX.CFG" || exit 2
  if [ -n "$initrd" ]; then
    cp -f "$initrd" "$dir/INITRD.CPI" || exit 2
    args="$args initrd=INITRD.CPI"
  fi
elif [ -n "$initrd" ]; then
  args="$args initrd=$(basename "$initrd")"   # expected inside the image
fi
[ -z "$opts" ] || args="$args $opts"
args="$args -- $cmdline"
[ -z "$emptyline" ] || args=""
[ -z "$paramword" ] || args=$paramword
if [ ${#args} -gt 126 ]; then
  echo "loader arguments are ${#args} characters; TOS passes at most 126: $args" >&2
  exit 2
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
[ -n "$log" ] || log=$work/hatari.log
: > "$log"

medium=(--harddrive "$dir" --auto 'C:\LINUX.TTP')
if [ -n "$image" ]; then
  medium=(--acsi "0=$image")
elif [ -n "$acsi" ]; then
  # one FAT partition on an Atari partition table (8 MB is the smallest),
  # holding the boot directory and EmuTOS's desktop file with an autostart
  img=${dir%/}.img
  size=$(( ($(du -sm "$dir" | cut -f1) + 2) * 2 ))
  [ "$size" -ge 8 ] || size=8
  rm -f "$img"
  mkdir "$work/image" && cp "$dir"/* "$work/image/" || exit 2
  printf '#Z 01 C:\\LINUX.TTP@\r\n' > "$work/image/EMUDESK.INF"
  atari-hd-image "$size" "$img" STLX "$work/image" > "$work/hdimage.log" 2>&1 || {
    echo "atari-hd-image failed:" >&2; cat "$work/hdimage.log" >&2; exit 2; }
  medium=(--acsi "0=$img")
fi

# the argument injection, after hatari-prg-args
printf '%s' "$args" > "$work/args"
printf '\0' >> "$work/args"
cat > "$work/pexec.ini" <<INI
b GemdosOpcode = 0x4B && OsCallParam = 0x0 :once :quiet :trace :file $work/start.ini
INI
cat > "$work/start.ini" <<INI
b pc = text :once :trace :quiet :file $work/basepage.ini
INI
cat > "$work/basepage.ini" <<INI
setopt dec
w "basepage+0x80" ${#args}
l $work/args "basepage+0x81"
INI
# a run that reaches the frame budget is a run that hung or looped: the CPU
# registers at that moment go into the log (look the pc up in System.map)
printf 'r\nc\n' > "$work/budget.ini"
echo "b VBL > $((vbls - 1)) :once :file $work/budget.ini" >> "$work/pexec.ini"

control=()
if [ -n "$driver" ]; then
  # the driver owns the socket and the screenshot; Hatari connects to it
  [ -x "$driver" ] || { echo "driver $driver is not executable" >&2; exit 2; }
  shotfile=${shot:-$work/shot.png}
  mkdir -p "$(dirname "$shotfile")"
  "$driver" "$work/ctl.sock" "$log" "$(readlink -f "$shotfile")" "$work" &
  driver_pid=$!
  for _ in $(seq 50); do [ -S "$work/ctl.sock" ] && break; sleep 0.1; done
  [ -S "$work/ctl.sock" ] || { echo "driver did not open $work/ctl.sock" >&2; exit 2; }
  control=(--control-socket "$work/ctl.sock" --screenshot-dir "$work")
elif [ -n "$shot" ]; then
  printf 'screenshot %s\nc\n' "$(readlink -f "$shot")" > "$work/shot.ini"
  echo "b ${shotcond:-VBL > $((vbls - 2))} :once :file $work/shot.ini" >> "$work/pexec.ini"
fi

SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy \
  hatari --machine "$machine" --cpuclock "$clock" --memsize "$ram" --monitor mono \
    --tos "$tos" "${medium[@]}" --conout 2 \
    --natfeats on --fast-forward on --statusbar off --confirm-quit off \
    --run-vbls "$vbls" --parse "$work/pexec.ini" "${control[@]}" ${HATARI_OPTS:-} >> "$log" 2>&1 </dev/null
status=$?
if [ -n "$driver" ]; then
  wait "$driver_pid"
  driver_status=$?
  grep "^fbcon-drive:\|^[a-z-]*-drive:" "$log" | tail -n 12
  [ "$driver_status" -eq 0 ] || echo "driver $driver exited $driver_status" >&2
fi

grep -E "^(NET)?LINUX\.TTP:" "$log"
if [ -n "$screen_only" ]; then
  if ! grep -Eq "^(NET)?LINUX\.TTP: RAM " "$log"; then
    echo "the loader did not reach the jump (hatari exit $status); log tail:" >&2
    grep -v "^WARN : Bus Error reading" "$log" | tail -n 20 >&2
    exit 5
  fi
  [ -z "$driver" ] || [ "$driver_status" -eq 0 ] || exit 1
  exit 0
fi
if [ -n "$expect" ]; then
  if grep -q "Linux version" "$log"; then
    echo "the loader booted the kernel; expected it to refuse with: $expect" >&2
    exit 5
  fi
  if grep -qF "LINUX.TTP: $expect" "$log"; then
    exit 0
  fi
  echo "the loader did not print '$expect'; log tail:" >&2
  grep -v "^WARN : Bus Error reading" "$log" | tail -n 20 >&2
  exit 5
fi

if grep -q "Linux version" "$log"; then
  grep -E "Linux version|atarist:|Kernel command line|stlx init:|stlx rootinit:|stlx install:|Memory:|Kernel panic|MemTotal|MemFree|initrd|Unpacking|acsi|AHDI|VFS:|EXT2-fs|FAT-fs|rdinit" "$log" |
    grep -Ev "^(NET)?LINUX\.TTP:"
  if grep -q "Kernel panic" "$log"; then
    echo "kernel panicked; log tail:" >&2
    grep -v "^WARN : Bus Error reading" "$log" | tail -n 40 >&2
    exit 3
  fi
  if ! grep -qF "Kernel command line: $cmdline" "$log"; then
    echo "the kernel's command line is not the one given ($cmdline)" >&2
    exit 4
  fi
  if [ -n "$require_root" ] && ! grep -q "VFS: Mounted root" "$log"; then
    echo "the root filesystem did not mount; log tail:" >&2
    grep -v "^WARN : Bus Error reading" "$log" | tail -n 20 >&2
    exit 6
  fi
  if [ -n "$expect_text" ] && ! grep -qF "$expect_text" "$log"; then
    echo "'$expect_text' is not in the log; log tail:" >&2
    grep -v "^WARN : Bus Error reading" "$log" | tail -n 20 >&2
    exit 7
  fi
  exit 0
fi
if grep -Eq "^(NET)?LINUX\.TTP: " "$log" && ! grep -Eq "^(NET)?LINUX\.TTP: RAM " "$log"; then
  echo "the loader stopped before the jump (hatari exit $status)" >&2
  exit 5
fi
echo "no kernel banner within $vbls frames (hatari exit $status); log tail:" >&2
grep -v "^WARN : Bus Error reading" "$log" | tail -n 30 >&2
exit 1
