#!/bin/bash
# Package the release directory for the trip to a machine: one zip named
# after the version, and a set of 720 KB floppies as ARJ volumes with the
# unarchiver on disk 1, every disk also as a .st and a .msa image.
#
# Usage: tools/dist.sh [-r RELEASE] [-o DIR]
#   -r RELEASE  the release directory (default build/release, tools/build-all.sh)
#   -o DIR      where the distribution goes (default build/dist)
#
# With <version> = git describe --always --dirty --tags, writes
#   DIR/stlx-<version>.zip       LINUX.TTP VMLINUX.BIN INSTALL.CPI ROOT.TGZ
#                                NETLINUX.TTP NETLINUX.BIN NETLINUX.CFG
#                                README.TXT LINUX.CFG INSTALL.CFG VERSION.TXT, flat, 8.3 names: unzip
#                                it into a folder of the TOS partition (STZip
#                                2.6 on the ST, anything on a PC); VERSION.TXT
#                                holds <version>
#   DIR/stlx-<version>-floppy/   the floppy set
#     disk1/   UNARJ.TTP UNARJ.TXT README.TXT STLX.ARJ
#     disk2/   STLX.A01; disk3/ STLX.A02 ... as many as the volumes need
#     disk1.st disk1.msa ...     720 KB double-density FAT images of each
#                                disk, one pair per disk: dd the .st onto a
#                                floppy from a PC, give the .msa to an ST
#                                imager or a Gotek
#     VERSION.TXT  floppy.txt    the version; the volume size and every
#                                disk's files
#   DIR/dist.txt                 what was written, with sizes
#
# ARJ volumes are what the Atari community uses for a file larger than a
# floppy (ARJ on the PC, UNARJ.TTP on the ST); no ST unzipper is known to
# read a split ZIP, so the floppy set is not ZIP like the single archive.
# The volume names are 8.3 for TOS; the version is in the directory name and
# in VERSION.TXT. The volume size is derived from a fresh image's free space,
# and the first volume is shortened by what else is on disk 1, so every disk
# fills as far as its FAT allows; mcopy refusing a file is the check that it
# did. arj and lhasa run in the build container (docker/Dockerfile): neither
# is a usual host tool. The ST unarchiver, UNARJ-ST 9.92 by the TOS-crew
# (multi-volume, pauses for the disk swap), is fetched from the URL below and
# checked against the pinned sha256; docs/unarj.md records what it is, why
# not the better-known UNARJ 2.30 (no multi-volume code), and the terms it
# ships under. tools/floppy-test.sh extracts the set in Hatari and compares
# every file with the release directory.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
rel=$bld/release
out=$bld/dist
while getopts "r:o:h" opt; do
  case $opt in
    r) rel=$OPTARG ;; o) out=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
files="LINUX.TTP VMLINUX.BIN INSTALL.CPI ROOT.TGZ README.TXT LINUX.CFG INSTALL.CFG NETLINUX.TTP NETLINUX.BIN NETLINUX.CFG"
for f in $files; do
  [ -f "$rel/$f" ] || { echo "dist: no $rel/$f (tools/build-all.sh makes the release)" >&2; exit 1; }
done
for t in zip unzip mformat mcopy mdir hmsa podman curl sha256sum; do
  command -v $t >/dev/null || { echo "dist: $t is not installed" >&2; exit 1; }
done
mkdir -p "$out" || exit 1
out=$(cd "$out" && pwd); rel=$(cd "$rel" && pwd)
log=$out/dist.log
: > "$log"
fail() { echo "dist: $*; the log is $log, its tail:" >&2; tail -n 15 "$log" >&2; exit 1; }
version=$(cd "$here" && git describe --always --dirty --tags 2>/dev/null) || version=unknown
[ "${STLX_CC:-stock}" = stock ] || version=$version-$STLX_CC   # never mistaken for a release

# the container with arj and lhasa; an image built before they were added
# to the Dockerfile is rebuilt (the toolchain layers are cached)
image=${STLX_IMAGE:-stlx-build}
if ! podman image exists "$image" ||
   ! podman run --rm "$image" bash -c 'command -v arj >/dev/null && command -v lhasa >/dev/null' 2>/dev/null; then
  echo "== building container image $image (arj and lhasa)"
  podman build -t "$image" "$here/docker" >> "$log" 2>&1 || fail "podman build failed"
fi

# ---- the ST unarchiver, pinned ---------------------------------------------
unarj_url='https://discmaster.textfiles.com/file/5622/The%20Atari%20Compendium%20(Toad%20Computers)%20(1994).iso/files/compress/arj_992a.lzh'
unarj_pkg_sha=157da6deb2161a47107caaaf2e1039eeba94080535f15e5f6be089bf2ed2fc45
unarj_ttp_sha=ebec4a54ac580c7ea128551b01c8e9fa444516c908871ce7727f088338465d4b
unarj_txt_sha=5689a5e02477fc464ec4f8083d685dd949c61a8c67f8f565c474ccc5455afd01
udir=$here/build/unarj
if [ ! -f "$udir/pkg/unarj.ttp" ] || [ ! -f "$udir/pkg/unarj.txt" ]; then
  mkdir -p "$udir/pkg" || exit 1
  if [ ! -f "$udir/arj_992a.lzh" ]; then
    echo "== fetching arj_992a.lzh (UNARJ-ST 9.92)"
    curl -fsSL -o "$udir/arj_992a.lzh" "$unarj_url" >> "$log" 2>&1 || fail "fetching $unarj_url failed"
  fi
  echo "$unarj_pkg_sha  $udir/arj_992a.lzh" | sha256sum -c --quiet - || fail "checksum mismatch on $udir/arj_992a.lzh"
  podman run --rm --userns=keep-id -v "$udir:/work" -w /work/pkg "$image" lhasa xq ../arj_992a.lzh >> "$log" 2>&1 ||
    fail "lhasa could not unpack arj_992a.lzh"
fi
echo "$unarj_ttp_sha  $udir/pkg/unarj.ttp" | sha256sum -c --quiet - || fail "checksum mismatch on unarj.ttp"
echo "$unarj_txt_sha  $udir/pkg/unarj.txt" | sha256sum -c --quiet - || fail "checksum mismatch on unarj.txt"

# ---- the staging directory: the release's files ------------------------------------
stage=$bld/dist-stage
rm -rf "$stage" && mkdir -p "$stage" || exit 1
for f in $files; do cp "$rel/$f" "$stage/$f" || exit 1; done
printf '%s\r\n' "$version" > "$stage/VERSION.TXT"
all="$files VERSION.TXT"

# ---- the zip -----------------------------------------------------------------
zipf=$out/stlx-$version.zip
rm -f "$zipf"
(cd "$stage" && zip -X -q "$zipf" $all) >> "$log" 2>&1 || fail "zip failed"
check=$(mktemp -d)
trap 'rm -rf "$check"' EXIT
unzip -q -d "$check" "$zipf" >> "$log" 2>&1 || fail "the zip does not unzip"
[ "$(cd "$check" && ls | sort | tr '\n' ' ')" = "$(echo $all | tr ' ' '\n' | sort | tr '\n' ' ')" ] || fail "the zip holds other files than $all"
for f in $all; do cmp -s "$check/$f" "$stage/$f" || fail "$f differs after unzip"; done
echo "== $zipf: $all, unzipped and compared"

# ---- the floppy set: disk 1's extras, the volume size, the volumes -------------
fdir=$out/stlx-$version-floppy
rm -rf "$fdir" && mkdir -p "$fdir/disk1" || exit 1
cp "$udir/pkg/unarj.ttp" "$fdir/disk1/UNARJ.TTP" && cp "$udir/pkg/unarj.txt" "$fdir/disk1/UNARJ.TXT" &&
cp "$stage/README.TXT" "$fdir/disk1/README.TXT" && cp "$stage/VERSION.TXT" "$fdir/VERSION.TXT" || exit 1

# what a fresh 720 KB FAT image has free, and the cluster it allocates in
mformat -C -f 720 -i "$check/fresh.st" :: >> "$log" 2>&1 || fail "mformat failed"
free=$(mdir -i "$check/fresh.st" :: | sed -n 's/^ *\([0-9 ]*[0-9]\) bytes free.*/\1/p' | tr -d ' ')
[ -n "$free" ] && [ "$free" -gt 0 ] || fail "could not read the free space of a fresh image"
cluster=1024
round() { echo $(( ($1 + cluster - 1) / cluster * cluster )); }
reserve=0
for f in "$fdir"/disk1/*; do reserve=$(( reserve + $(round "$(stat -c %s "$f")") )); done
vol=$(( free - cluster ))      # a volume's own cluster rounding stays inside the image

voldir=$bld/dist-volumes
rm -rf "$voldir" && mkdir -p "$voldir" || exit 1
# -e: no paths; -y: no questions (the next-volume one included); -2d: headers
# an ARJ 2.41 reader takes; -jm: best compression; -v/-vr: the volume size and
# what disk 1 keeps back for the unarchiver and the README
podman run --rm --userns=keep-id -v "$stage:/work:ro" -v "$voldir:/vol" -w /vol "$image" \
  arj a -e -y -2d -jm -v$vol -vr$reserve STLX.ARJ $(for f in $all; do printf '/work/%s ' "$f"; done) >> "$log" 2>&1 ||
  fail "arj failed"
podman run --rm --userns=keep-id -v "$voldir:/vol" -w /vol "$image" arj t -v -y STLX.ARJ >> "$log" 2>&1 ||
  fail "arj t failed on the volumes"
[ -f "$voldir/STLX.ARJ" ] || fail "arj wrote no STLX.ARJ"
mv "$voldir/STLX.ARJ" "$fdir/disk1/" || exit 1
n=1
for v in $(cd "$voldir" && ls STLX.A[0-9][0-9] 2>/dev/null | sort); do
  n=$((n + 1))
  mkdir -p "$fdir/disk$n" && mv "$voldir/$v" "$fdir/disk$n/" || exit 1
done
disks=$n

# ---- the images, one .st and one .msa per disk; every disk's files must fit ---
{
  echo "stlx $version: $disks floppies, 720 KB double density"
  echo "volume size $vol bytes, $reserve bytes kept back on disk 1 (a fresh image has $free bytes free)"
} > "$fdir/floppy.txt"
for i in $(seq 1 $disks); do
  st=$fdir/disk$i.st
  mformat -C -f 720 -v "STLX$i" -N "$(printf '%08x' $((RANDOM * 65536 + RANDOM)))" -i "$st" :: >> "$log" 2>&1 || fail "mformat of disk $i failed"
  # TOS tells one floppy from another by a 24-bit serial at bytes 8..10 of
  # the boot sector (the ST has no disk-change line: the write-protect flip
  # is the first signal, the serial the second); mformat leaves its name
  # there, the same on every disk, so each disk gets its own. The sector's
  # big-endian word sum must not be 0x1234, or TOS would run it as a boot
  # sector: the serial is drawn again if it is.
  python3 -I - "$st" "$i" <<'PY' || fail "could not set the serial of disk $i"
import os, sys
path, n = sys.argv[1], int(sys.argv[2])
with open(path, "r+b") as f:
    b = bytearray(f.read(512))
    while True:
        b[8:11] = bytes([n & 0xff]) + os.urandom(2)
        if sum(int.from_bytes(b[i:i + 2], "big") for i in range(0, 512, 2)) & 0xffff != 0x1234:
            break
    f.seek(0)
    f.write(b)
PY
  for f in "$fdir"/disk$i/*; do
    mcopy -i "$st" "$f" "::/$(basename "$f")" >> "$log" 2>&1 || fail "disk $i: $(basename "$f") does not fit"
  done
  hmsa "$st" >> "$log" 2>&1 && [ -f "$fdir/disk$i.msa" ] || fail "hmsa failed on disk $i"
  # the .msa converted back must be the .st
  rm -rf "$check/msa" && mkdir "$check/msa" && cp "$fdir/disk$i.msa" "$check/msa/disk.msa" &&
    hmsa "$check/msa/disk.msa" >> "$log" 2>&1 && cmp -s "$check/msa/disk.st" "$st" || fail "disk $i: the .msa does not convert back to the .st"
  { echo; echo "disk $i:"; mdir -i "$st" :: | grep -v '^ *$'; } >> "$fdir/floppy.txt"
done
echo "== $fdir: $disks disks, volume size $vol bytes ($reserve reserved on disk 1)"

# ---- what was written ---------------------------------------------------------
{
  echo "stlx $version"
  (cd "$out" && ls -l "stlx-$version.zip" | awk '{printf "%-40s %10d bytes\n", $NF, $5}')
  (cd "$fdir" && for f in disk*.st disk*.msa; do ls -l "$f" | awk -v d="stlx-$version-floppy/" '{printf "%-40s %10d bytes\n", d $NF, $5}'; done)
  (cd "$fdir" && for d in disk*/; do for f in "$d"*; do ls -l "$f" | awk -v d="stlx-$version-floppy/" '{printf "%-40s %10d bytes\n", d $NF, $5}'; done; done)
} | tee "$out/dist.txt"
