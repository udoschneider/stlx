#!/bin/bash
# The ACSI root check: build a two-partition ACSI image from the current
# loader, kernel and rootinit, boot it twice in headless Hatari with root on
# the ext2 partition, and verify that the first boot writes the marker file,
# the second finds it, and both read 1 MB from the partition.
#
# Usage: tools/acsi-root-test.sh [options]
#   -d DIR    work directory (default build/acsi-test): boot/, root/, disk.img,
#             run1.log, run2.log
#   -m MACH   Hatari machine (default megaste), -c CLOCK (16), -r RAM MB (4)
#   -o OPTS   loader options, e.g. "cpu=16 cache=on" to run the Mega STE at
#             16 MHz (EmuTOS leaves it at 8 MHz; the time the read reports
#             is emulated machine time, so this matters for the number)
#   KERNEL=FILE in the environment boots that kernel instead of
#             build/kbuild-st/vmlinux.bin (a candidate's footprint, say)
#   -k        keep an existing disk.img instead of making a new one (a third
#             run, say, or an image prepared by hand)
#
# Exit status: 0 when both boots pass, otherwise the exit status of the
# failing tools/hatari-ttp-boot.sh run (3 panic, 6 root did not mount, 7 the
# expected rootinit line is missing) or 2 for a setup error.
#
# The kernel command line is "console=nfcon debug=nfcon root=/dev/acsi0p2 rw
# rdinit=/none init=/init": rdinit=/none makes the kernel skip the built-in
# initramfs's /init and mount root= instead (see tools/hatari-ttp-boot.sh).
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
dir=$bld/acsi-test
machine=megaste clock=16 ram=4 keep= opts=
while getopts "d:m:c:r:o:kh" opt; do
  case $opt in
    d) dir=$OPTARG ;; m) machine=$OPTARG ;; c) clock=$OPTARG ;; r) ram=$OPTARG ;; k) keep=1 ;;
    o) opts=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done

kernel=${KERNEL:-$bld/kbuild-st/vmlinux.bin}
ttp=$bld/loader/LINUX.TTP
rootinit=$bld/userland/rootinit
for f in "$kernel" "$ttp" "$rootinit"; do
  [ -f "$f" ] || { echo "missing $f (tools/kbuild.sh, tools/ttpbuild.sh, tools/userbuild.sh)" >&2; exit 2; }
done

img=$dir/disk.img
if [ -z "$keep" ] || [ ! -f "$img" ]; then
  rm -rf "$dir/boot" "$dir/root"
  mkdir -p "$dir/boot" "$dir/root/dev" "$dir/root/proc" || exit 2
  cp "$ttp" "$dir/boot/LINUX.TTP" && cp "$kernel" "$dir/boot/VMLINUX.BIN" || exit 2
  printf '#Z 01 C:\\LINUX.TTP@\r\n' > "$dir/boot/EMUDESK.INF"
  cp "$rootinit" "$dir/root/init" && chmod 755 "$dir/root/init" || exit 2
  "$here/tools/mkacsi-image.sh" "$img" "$dir/boot" "$dir/root" > /dev/null || exit 2
fi

cmdline="console=nfcon debug=nfcon root=/dev/acsi0p2 rw rdinit=/none init=/init"
boot() { # run number, expected rootinit line
  echo "== boot $1 ($machine, $clock MHz, $ram MB${opts:+, $opts}): expecting \"$2\""
  "$here/tools/hatari-ttp-boot.sh" -I "$img" -R -e "stlx rootinit: $2" -l "$dir/run$1.log" \
    -m "$machine" -c "$clock" -r "$ram" ${opts:+-o "$opts"} -- $cmdline |
    grep -E "acsi|AHDI|VFS: Mounted|EXT2|rootinit|rdinit"
  return "${PIPESTATUS[0]}"
}
boot 1 "marker written" || exit $?
boot 2 "marker found" || exit $?
echo "== both boots passed"
