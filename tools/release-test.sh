#!/bin/bash
# The release check: boot a copy of the release's disk.img in headless Hatari
# with each of its two loaders, started as a double-click and Return start
# them (an empty parameter line), and hold the memory promise of the kernel
# without networking.
#
# Usage: tools/release-test.sh [options]
#   -r RELEASE  the release directory (default build/release, tools/build-all.sh)
#   -d DIR      work directory (default build/release-test)
#   -f KB       the floor for the available memory at the prompt of LINUX.TTP's
#               kernel, as "free" shows it (default 1100)
#
# Runs, side by side (Mega STE, 4 MB, the clock as LINUX.CFG leaves it):
#   small  LINUX.TTP reads LINUX.CFG and starts VMLINUX.BIN: the prompt, no
#          /proc/net, at least KB available, a free block of 1 MB, slipup and
#          ssh naming NETLINUX.TTP
#   net    NETLINUX.TTP reads NETLINUX.CFG and starts NETLINUX.BIN: the prompt,
#          /proc/net there
# What the network does is tools/slip-test.sh's and tools/ssh-test.sh's.
#
# Exit status: 0 passed; 1 a boot or a step failed; 2 setup; 3 a wrong kernel or
# a missing message; 4 less memory than the floor, or no 1 MB block.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
rel=$bld/release dir=$bld/release-test floor=1100
while getopts "r:d:f:h" opt; do
  case $opt in
    r) rel=$OPTARG ;; d) dir=$OPTARG ;; f) floor=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
[ -f "$rel/disk.img" ] || { echo "no $rel/disk.img (tools/build-all.sh)" >&2; exit 2; }
mkdir -p "$dir" && dir=$(cd "$dir" && pwd) || exit 2
rel=$(cd "$rel" && pwd)
cd "$here" || exit 2   # screen-text.py finds the kernel's font from here

scenario_small() {
  cat <<'EOF'
wait-screen / #
type free; cat /proc/buddyinfo; ls -d /proc/net; echo ok-"1"
wait-screen ok-1
shot small-mem
type slipup; ssh nobody@nowhere; echo ok-"2"
wait-screen ok-2
shot small-msg
type poweroff
EOF
}
scenario_net() {
  cat <<'EOF'
wait-screen / #
type free; cat /proc/buddyinfo; ls -d /proc/net; echo ok-"1"
wait-screen ok-1
shot net-mem
type poweroff
EOF
}
run() { # name, loader
  local name=${1:?} loader=${2:?}
  rm -f "${dir:?}/${name:?}.log" "${dir:?}/${name:?}-mem.png" "${dir:?}/${name:?}-msg.png"
  cp "$rel/disk.img" "$dir/$name.img" || return 2
  printf '#Z 01 C:\\%s@\r\n' "$loader" > "$dir/$name.inf"
  MTOOLS_NO_VFAT=1 mcopy -o -i "$dir/$name.img@@512" "$dir/$name.inf" ::/EMUDESK.INF || return 2
  "scenario_$name" > "$dir/$name.drive"
  STLX_DRIVE_WAIT=90 STLX_DRIVE=$dir/$name.drive "$here/tools/hatari-ttp-boot.sh" -I "$dir/$name.img" -C -Q \
    -K "$here/tools/shell-drive.py" -s "$dir/$name.png" -n 60000 -l "$dir/$name.log" > "$dir/$name.out" 2>&1 &&
    grep -q 'shell-drive: typed "poweroff"' "$dir/$name.log"
}
text() { python3 -I "$here/tools/screen-text.py" "$dir/$1.png" 2>/dev/null | sed 's/^ *[0-9]*|//'; }

run small LINUX.TTP & a=$!
run net NETLINUX.TTP & b=$!
wait $a; sa=$?
wait $b; sb=$?
if [ $sa -ne 0 ] || [ $sb -ne 0 ]; then
  echo "== a run failed (LINUX.TTP $sa, NETLINUX.TTP $sb); see $dir/*.log" >&2
  grep -h "shell-drive: timeout\|shell-drive: no " "$dir"/small.log "$dir"/net.log >&2
  exit 1
fi

bad=0
check() { local what=$1; shift; if "$@"; then echo "== $what: ok"; else echo "== $what: FAILED" >&2; bad=3; fi; }
on() { text "$1" | tr -d '\n' | grep -qF -- "$2"; }   # a long line wraps at 80 columns
loader() { grep -q "^$2: $3: .*root=/dev/acsi0p2" "$dir/$1.log" && grep -q "^$2: .*$4" "$dir/$1.log"; }
has_net() { text "$1" | grep -q '^/proc/net'; }
avail() { text "$1" | awk '/^Mem:/ {print $7; exit}'; }
# /proc/buddyinfo's line, which wraps: free blocks of order 8 (1 MB) and up
big() { text "$1" | tr '\n' ' ' | sed -n 's/.*Node 0, zone *DMA//p' | awk '{n = 0; for (i = 9; i <= 11; i++) n += $i; print n + 0}'; }
check "LINUX.TTP reads LINUX.CFG and loads VMLINUX.BIN" loader small LINUX.TTP LINUX.CFG VMLINUX.BIN
check "NETLINUX.TTP reads NETLINUX.CFG and loads NETLINUX.BIN" loader net NETLINUX.TTP NETLINUX.CFG NETLINUX.BIN
if has_net small-mem; then echo "== VMLINUX.BIN has networking: FAILED" >&2; bad=3; fi
check "NETLINUX.BIN has networking" has_net net-mem
check "slipup names NETLINUX.TTP" on small-msg "stlx slipup: this kernel has no networking. Start Linux with NETLINUX.TTP"
check "ssh names NETLINUX.TTP" on small-msg "stlx ssh: this kernel has no networking. Start Linux with NETLINUX.TTP"
if grep -hE 'nommu: Alloc|Out of memory|Kernel panic' "$dir"/small.log "$dir"/net.log; then bad=3; fi
kb=$(avail small-mem) blocks=$(big small-mem)
echo "== memory at the prompt: LINUX.TTP ${kb:-?} KB, floor $floor KB, free 1 MB blocks: ${blocks:-?}; NETLINUX.TTP $(avail net-mem) KB"
if [ "${kb:-0}" -lt "$floor" ] || [ "${blocks:-0}" -lt 1 ]; then
  [ $bad -ne 0 ] || bad=4
  echo "== memory: FAILED" >&2
fi
[ $bad -ne 0 ] || echo "== passed"
exit $bad
