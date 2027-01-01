#!/bin/bash
# Boot the Atari ST kernel in headless Hatari and check for its banner.
#
# Usage: tools/hatari-boot.sh [options]
#   -k FILE   kernel binary (default build/kbuild-st/vmlinux.bin)
#   -a ADDR   load address, hex (default from CONFIG_KERNELBASE in the
#             build's .config, else 0x1000)
#   -n VBLS   give up after this many frames (default 4000; mono is 71 Hz)
#   -s FILE   also take a PNG screenshot of the ST screen two frames before
#             the budget ends (a kernel that powers off earlier leaves none)
#   -l FILE   keep the full Hatari log here (default: a temp file, shown on failure)
#   -m MACH   Hatari machine (default megaste), -c CLOCK (16), -r RAM MB (4)
#
# Exit status: 0 if "Linux version" appeared on the NatFeats console within
# the frame budget, 1 if not, 2 on a usage or setup error, 3 if the banner
# appeared but the kernel panicked afterwards.
#
# How the kernel gets in: Hatari starts EmuTOS; a conditional breakpoint
# fires after a few frames and the debugger loads the kernel binary at its
# link address, points PC at it with the supervisor bit set and interrupts
# off, and continues. The kernel takes over the machine from there, without
# a loader handoff (docs/boot-handoff.md), so it runs on its compiled-in RAM
# size and command line. This is the first-boot milestone's loading path,
# kept as the check that the kernel still boots without a loader; the real
# path is tools/hatari-ttp-boot.sh through LINUX.TTP.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
kernel=$bld/kbuild-st/vmlinux.bin
addr=
vbls=4000
shot=
log=
machine=megaste clock=16 ram=4
while getopts "k:a:n:s:l:m:c:r:h" opt; do
  case $opt in
    k) kernel=$OPTARG ;; a) addr=$OPTARG ;; n) vbls=$OPTARG ;; s) shot=$OPTARG ;;
    l) log=$OPTARG ;; m) machine=$OPTARG ;; c) clock=$OPTARG ;; r) ram=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
[ -f "$kernel" ] || { echo "no kernel at $kernel (run tools/kbuild.sh)" >&2; exit 2; }
kernel=$(readlink -f "$kernel")
if [ -z "$addr" ]; then
  cfg=$(dirname "$kernel")/.config
  addr=$(grep -s '^CONFIG_KERNELBASE=' "$cfg" | cut -d= -f2)
  addr=${addr:-0x1000}
fi
addr=${addr#0x}

tos=${EMUTOS:-$here/build/emutos/etos256uk.img}
[ -f "$tos" ] || "$here/tools/fetch-emutos.sh" >/dev/null || exit 2

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
[ -n "$log" ] || log=$work/hatari.log
: > "$log"

cat > "$work/load.ini" <<INI
loadbin $kernel \$$addr
r pc=\$$addr
r sr=\$2700
c
INI
{
  echo "b VBL > 20 :once :file $work/load.ini"
  if [ -n "$shot" ]; then
    printf 'screenshot %s\nc\n' "$(readlink -f "$shot")" > "$work/shot.ini"
    echo "b VBL > $((vbls - 2)) :once :file $work/shot.ini"
  fi
} > "$work/boot.ini"

SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy \
  hatari --machine "$machine" --cpuclock "$clock" --memsize "$ram" --monitor mono \
    --tos "$tos" --natfeats on --fast-forward on --statusbar off --confirm-quit off \
    --run-vbls "$vbls" --parse "$work/boot.ini" >> "$log" 2>&1 </dev/null
status=$?

if grep -q "Linux version" "$log"; then
  grep -E "Linux version|atarist:|stlx init:|Memory:|Freeing unused|Kernel panic|MemTotal|MemFree" "$log"
  if grep -q "Kernel panic" "$log"; then
    echo "kernel panicked; log tail:" >&2
    grep -v "^WARN : Bus Error reading" "$log" | tail -n 40 >&2
    exit 3
  fi
  exit 0
fi
echo "no kernel banner within $vbls frames (hatari exit $status); log tail:" >&2
tail -n 30 "$log" >&2
exit 1
