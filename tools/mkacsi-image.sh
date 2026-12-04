#!/bin/bash
# Make an ACSI disk image with an Atari (AHDI) partition table: a FAT boot
# partition TOS reads, holding the loader and the kernel, and a Linux ext2
# root partition.
#
# Usage: tools/mkacsi-image.sh [options] IMAGE BOOTDIR [ROOTDIR]
#   -b MB     size of the FAT boot partition (default 8; 8 is the smallest
#             size the FAT16 recipe below is known to work with on TOS)
#   -r MB     size of the ext2 root partition (default 8)
#   -n FILE   device nodes to create on the root partition, one per line:
#             "/dev/name c|b major minor" (tools/mkroot.sh writes such a
#             list); /dev/console is always created
#   -E        leave the root partition blank (typed LNX, all zero, no
#             filesystem): what a TOS partitioner leaves for the installer
#             to fill; ROOTDIR is not needed then
#   -X        add an XGM extended chain after the root partition, the layout
#             HDDRIVER writes for more than four partitions: slot 3 of the
#             root sector points at a 5 MB region whose chain holds a 1 MB
#             RAW partition and a 4 MB blank LNX one, which the kernel (and
#             the installer's acsipart) number p3 and p4
#   -v        show the partition table that was written
# BOOTDIR is copied onto the boot partition as is (8.3 upper-case names, so
# put LINUX.TTP, VMLINUX.BIN and, for autostart, an EMUDESK.INF there);
# ROOTDIR becomes the root partition's content, plus the device nodes, made
# with debugfs so no root privileges are needed.
#
# Layout, in 512-byte sectors: sector 0 is the root sector with hd_siz at
# 0x1c2 and the four partition entries at 0x1c6 (flag, 3-byte id, start,
# size; big-endian; ids GEM/BGM for TOS, LNX for Linux). Partition 1 starts
# at sector 1, partition 2 right after it. An XGM entry's start is the
# extended region; the sector there is a sub-root sector whose first entry
# is the sub-partition (start relative to that sector) and whose second, if
# active and XGM, links to the next sub-root sector (start relative to the
# region). atari-hd-image (Hatari) writes a DOS MBR instead, which TOS also
# reads but the kernel's Atari partition parser does not, so this script
# writes the root sector itself and reuses atari-hd-image's TOS-compatible
# FAT16 recipe (mkdosfs -A, 2 sectors per cluster, sector count aligned to
# mtools' track size).
set -euo pipefail
boot_mb=8 root_mb=8 verbose= nodes= empty= xgm=
while getopts "b:r:n:EXvh" opt; do
  case $opt in
    b) boot_mb=$OPTARG ;; r) root_mb=$OPTARG ;; v) verbose=1 ;; n) nodes=$OPTARG ;;
    E) empty=1 ;; X) xgm=1 ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
shift $((OPTIND - 1))
if [ -n "$empty" ]; then
  [ $# -eq 2 ] || [ $# -eq 3 ] || { echo "usage: $0 [-b MB] [-r MB] [-X] [-v] -E IMAGE BOOTDIR" >&2; exit 2; }
else
  [ $# -eq 3 ] || { echo "usage: $0 [-b MB] [-r MB] [-n NODES] [-X] [-v] IMAGE BOOTDIR ROOTDIR" >&2; exit 2; }
fi
img=$1 bootdir=$2 rootdir=${3:-}
[ -d "$bootdir" ] || { echo "no boot directory $bootdir" >&2; exit 2; }
[ -n "$empty" ] || [ -d "$rootdir" ] || { echo "no root directory $rootdir" >&2; exit 2; }
PATH=/sbin:/usr/sbin:$PATH
for t in mkdosfs mcopy mke2fs debugfs python3; do
  command -v "$t" >/dev/null || { echo "$t not found" >&2; exit 2; }
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

boot_sectors=$((boot_mb * 2048))      # partition 1: sectors 1 .. boot_sectors-1
root_sectors=$((root_mb * 2048))      # partition 2: boot_sectors .. +root_sectors
total=$((boot_sectors + root_sectors))
part1_size=$((boot_sectors - 1))
id1=GEM; [ "$part1_size" -ge 32768 ] && id1=BGM   # TOS: BGM from 16 MB up
# the XGM chain: a 1 MB RAW sub-partition and a 4 MB LNX one, each behind
# its sub-root sector
xgm_start=$total xgm_sub1=2048 xgm_sub2=8192
[ -z "$xgm" ] || total=$((total + xgm_sub1 + xgm_sub2))

# the root sector, and the chain's sub-root sectors
python3 -I - "$img" "$total" "$id1:1:$part1_size" "LNX:$boot_sectors:$root_sectors" \
  ${xgm:+"XGM:$xgm_start:$((xgm_sub1 + xgm_sub2))" "chain:$xgm_start:$xgm_sub1:$xgm_sub2"} <<'PY'
import struct, sys
img, total = sys.argv[1], int(sys.argv[2])
entries = [a for a in sys.argv[3:] if not a.startswith("chain:")]
chain = [a for a in sys.argv[3:] if a.startswith("chain:")]

def entry(buf, i, pid, st, sz, flag=0x01):
    struct.pack_into(">B3sII", buf, 0x1c6 + 12 * i, flag, pid.encode(), st, sz)

rs = bytearray(512)
struct.pack_into(">I", rs, 0x1c2, total)
for i, e in enumerate(entries):
    pid, st, sz = e.split(":")
    entry(rs, i, pid, int(st), int(sz))
with open(img, "wb") as f:
    f.write(rs)
    f.truncate(total * 512)
    if chain:
        _, start, s1, s2 = chain[0].split(":")
        start, s1, s2 = int(start), int(s1), int(s2)
        # first sub-root sector: RAW at +1, link to the second sub-root sector
        sub = bytearray(512)
        entry(sub, 0, "RAW", 1, s1 - 1)
        entry(sub, 1, "XGM", s1, s2)     # relative to the extended region
        f.seek(start * 512)
        f.write(sub)
        # second: LNX at +1, no link
        sub = bytearray(512)
        entry(sub, 0, "LNX", 1, s2 - 1)
        f.seek((start + s1) * 512)
        f.write(sub)
PY

# the FAT boot partition, atari-hd-image's recipe
tracksize=32
clusters=$((part1_size / 2))
while [ $clusters -gt 32765 ]; do clusters=$((clusters / 2)); tracksize=$((tracksize * 2)); done
fat_sectors=$((part1_size / tracksize * tracksize))
mkdosfs -A -F 16 -n STLX -C "$work/boot.fat" $((fat_sectors / 2)) > /dev/null
if [ -n "$(ls -A "$bootdir")" ]; then
  MTOOLS_NO_VFAT=1 mcopy -i "$work/boot.fat" -spm "$bootdir"/* ::
fi
dd if="$work/boot.fat" of="$img" bs=512 seek=1 conv=notrunc status=none

if [ -z "$empty" ]; then
  # the ext2 root partition, populated from ROOTDIR without root privileges
  mke2fs -q -F -t ext2 -b 1024 -L stlxroot -d "$rootdir" -E root_owner=0:0 \
    "$work/root.ext2" $((root_sectors / 2))
  # mke2fs -d keeps the host's uid and gid on every copied entry (root_owner
  # applies to the root inode only), so hand them all to root here; debugfs's
  # mknod takes a name in its working directory, not a path (a "mknod
  # dev/console" makes a root entry called "dev/console"), hence the cd.
  [ -d "$rootdir/dev" ] || debugfs -w -R "mkdir dev" "$work/root.ext2" > /dev/null 2>&1
  {
    (cd "$rootdir" && find . -mindepth 1 -printf '/%P\n') | while read -r p; do
      printf 'sif "%s" uid 0\nsif "%s" gid 0\n' "$p" "$p"
    done
    echo "cd dev"
    echo "mknod console c 5 1"
    [ -z "$nodes" ] || while read -r p type maj min; do
      case "$p" in ""|"#"*|/dev/console) continue ;; esac
      echo "mknod ${p#/dev/} $type $maj $min"
    done < "$nodes"
  } > "$work/mknod.cmds"
  debugfs -w -f "$work/mknod.cmds" "$work/root.ext2" > "$work/debugfs.log" 2>&1 ||
    { cat "$work/debugfs.log" >&2; exit 1; }
  if grep -qi "not found\|error\|usage" "$work/debugfs.log"; then
    grep -i "not found\|error\|usage" "$work/debugfs.log" >&2; exit 1
  fi
  dd if="$work/root.ext2" of="$img" bs=512 seek="$boot_sectors" conv=notrunc status=none
fi

if [ -n "$verbose" ]; then
  printf '%s: %d sectors (%d MB)\n' "$img" "$total" $((total / 2048))
  printf '  1 %s start %d size %d (FAT16, %d KB usable)\n' "$id1" 1 "$part1_size" $((fat_sectors / 2))
  printf '  2 LNX start %d size %d (%s)\n' "$boot_sectors" "$root_sectors" "$([ -n "$empty" ] && echo blank || echo ext2)"
  if [ -n "$xgm" ]; then
    printf '  XGM start %d size %d:\n' "$xgm_start" $((xgm_sub1 + xgm_sub2))
    printf '  3 RAW start %d size %d (blank)\n' $((xgm_start + 1)) $((xgm_sub1 - 1))
    printf '  4 LNX start %d size %d (blank)\n' $((xgm_start + xgm_sub1 + 1)) $((xgm_sub2 - 1))
  fi
fi
