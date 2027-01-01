#!/bin/bash
# How fast the system is, in the ST's own time: for comparing two compilers
# or two versions. Nothing is typed, a script runs as init, so the numbers
# repeat. Emulated time: the load of this machine does not change them.
#
# Usage: tools/speed-test.sh [-d DIR]
#   -d DIR   work directory (default build/speed-test)
#   STLX_CC  which compiler's build is measured (tools/cc.sh)
#
# Boots the ext2 root with the kernel without networking, side by side as a
# Mega STE at 16 MHz with the cache and as an ST at 8 MHz, and prints for
# each, in seconds: the uptime when init starts; 20 programs started one
# after the other (BusyBox by its path, so each is a real exec); 20 pipelines
# of two; 200 rounds of a loop in the shell; BusyBox's 280 KB read and
# searched by grep twice; 200 lines of text on the ST's screen.
# The same lines go to DIR/results.txt. HZ is 25: one step is 0.04 s.
#
# Exit status: 0 measured; 2 setup; 3 a boot failed or a number is missing.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
dir=$bld/speed-test
while getopts "d:h" opt; do
  case $opt in
    d) dir=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
kernel=$bld/kbuild-st/vmlinux.bin ttp=$bld/loader/LINUX.TTP
for f in "$kernel" "$ttp" "$bld/userland/stlxinit" "$bld/busybox/busybox"; do
  [ -f "$f" ] || { echo "missing $f (tools/build-all.sh)" >&2; exit 2; }
done
rm -rf "$dir/boot" "$dir/root"; mkdir -p "$dir/boot" && dir=$(cd "$dir" && pwd) || exit 2
cp "$ttp" "$dir/boot/LINUX.TTP" && cp "$kernel" "$dir/boot/VMLINUX.BIN" || exit 2
printf '#Z 01 C:\\LINUX.TTP@\r\n' > "$dir/boot/EMUDESK.INF"
"$here/tools/mkroot.sh" -e "$dir" > "$dir/stage.txt" || exit 2
cat > "$dir/root/speed.sh" <<'SH'
/bin/mount -t proc proc /proc
export PATH=/bin:/sbin:/usr/bin
now() { echo "stlx speed: $1"; cat /proc/uptime; }
now init
/bin/busybox uname > /dev/null
now exec0
i=0; while [ $i -lt 20 ]; do /bin/busybox uname > /dev/null; i=$((i+1)); done
now exec1
i=0; while [ $i -lt 20 ]; do echo x | /bin/busybox cat > /dev/null; i=$((i+1)); done
now pipe1
i=0; while [ $i -lt 200 ]; do i=$((i+1)); done
now loop1
i=0; while [ $i -lt 2 ]; do /bin/busybox grep -c stlxnothere /bin/busybox > /dev/null; i=$((i+1)); done
now grep1
i=0; while [ $i -lt 200 ]; do echo "line $i of the text on the screen" > /dev/tty1; i=$((i+1)); done
now text1
echo "stlx speed: done"
poweroff -f
SH
"$here/tools/mkacsi-image.sh" -n "$dir/nodes" "$dir/a.img" "$dir/boot" "$dir/root" > /dev/null && cp "$dir/a.img" "$dir/b.img" || exit 2
boot() { # name, image, options
  local name=$1 img=$2; shift 2
  "$here/tools/hatari-ttp-boot.sh" -I "$dir/$img.img" -R -e "stlx speed: done" -n 40000 -l "$dir/$name.log" "$@" -- \
    console=tty0 console=nfcon root=/dev/acsi0p2 rw rdinit=/none init=/bin/sh -- /speed.sh > "$dir/$name.out" 2>&1
}
boot 16 a -o "cpu=16 cache=on" & p=$!
boot 8 b -m st -c 8 & q=$!
wait $p; a=$?; wait $q; b=$?
[ $a -eq 0 ] && [ $b -eq 0 ] || { echo "== a boot failed ($a, $b); see $dir/*.out" >&2; exit 3; }
{
  echo "compiler: $(cat "$bld/COMPILER" 2>/dev/null)"
  for m in 16 8; do
    tr -d '\r' < "$dir/$m.log" | awk -v m=$m '/^stlx speed: [a-z]+[01]?$/ {want = $3; next}
      want != "" && /^[0-9]+\.[0-9]+ [0-9]/ {t[want] = $1; n++; want = ""}
      END {if (n != 7) exit 3
        printf "%2d MHz: init %.2f  20 programs %.2f  20 pipelines %.2f  loop %.2f  grep %.2f  screen %.2f\n", m, t["init"],
          t["exec1"] - t["exec0"], t["pipe1"] - t["exec1"], t["loop1"] - t["pipe1"], t["grep1"] - t["loop1"], t["text1"] - t["grep1"]}' || exit 3
  done
} > "$dir/results.txt" || { echo "== a number is missing; see $dir/*.log" >&2; exit 3; }
cat "$dir/results.txt"
