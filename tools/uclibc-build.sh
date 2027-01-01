#!/bin/bash
# Build uClibc-ng without threads into its own sysroot, build/uclibc/sysroot,
# which tools/busybox-build.sh and tools/userbuild.sh link against.
#
# Usage: tools/uclibc-build.sh [-f]     -f rebuild even if the sysroot is there
#
# The toolchain's own uClibc-ng has LinuxThreads, whose tables sit in every
# program's data block. Nothing in stlx uses threads, and on this no-MMU
# kernel a program starts only if one contiguous block fits its data, bss and
# stack, so those tables decide whether a command runs at all once memory is
# fragmented (the slip_networking item). The recipe is nugget-linux's
# (docker/build-uclibc.sh there): the toolchain's configuration, read back
# from its installed uClibc_config.h, minus threads, with 512-byte stdio
# buffers. The toolchain volume is only read.
#
# The tarball is downloaded once into build/uclibc/src and checked against the
# sha256 pinned below (downloads.uclibc-ng.org's .sha256, 2026-12-27).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
ver=1.0.54
sha=d1ecf65cc2217dd4118a4dafc1abf27c585b5cb578f3bd7991fc640b79643ff2
out=$bld/uclibc
force=
while getopts "fh" opt; do
  case $opt in
    f) force=1 ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
image=${STLX_IMAGE:-stlx-build}
cross=${CROSS_COMPILE:-m68k-atarist-uclinux-uclibc-}
if [ -z "$force" ] && [ -f "$out/sysroot/.stlx-$ver" ]; then
  echo "uClibc-ng $ver without threads: already in $out/sysroot"
  exit 0
fi
mkdir -p "$out/src"
tarball=$out/src/uClibc-ng-$ver.tar.xz
[ -f "$tarball" ] || curl -fsSL -o "$tarball" "https://downloads.uclibc-ng.org/releases/$ver/uClibc-ng-$ver.tar.xz"
echo "$sha  $tarball" | sha256sum -c --quiet - || { echo "checksum mismatch on $tarball" >&2; exit 1; }
if ! podman image exists "$image"; then
  echo "building container image $image (once; builds crosstool-ng)"
  podman build -t "$image" "$here/docker"
fi
podman run --rm --userns=keep-id -v "$out:/out" -v "$xtools":/home/build/x-tools:ro \
  -e CROSS="$cross" -e VER="$ver" -e JOBS="${JOBS:-$(nproc)}" "$image" bash -ec '
    SYS=$(${CROSS}gcc -print-sysroot)
    [ -f "$SYS/usr/include/bits/uClibc_config.h" ] || { echo "no toolchain (docker/README.md)" >&2; exit 2; }
    rm -rf /out/build /out/sysroot && mkdir /out/build && cd /out/build
    tar xf /out/src/uClibc-ng-$VER.tar.xz && cd uClibc-ng-$VER
    sed -n -e "s/^#define __\([A-Za-z0-9_]*\)__ 1\$/\1=y/p" \
           -e "s/^#define __\([A-Za-z0-9_]*\)__ \(.*\)\$/\1=\2/p" \
           -e "s/^#undef __\([A-Za-z0-9_]*\)__\$/# \1 is not set/p" \
      "$SYS/usr/include/bits/uClibc_config.h" | grep -vE "THREADS|STDIO_BUFSIZ" > .config
    cat >> .config <<CFG
# UCLIBC_HAS_THREADS is not set
# UCLIBC_HAS_LINUXTHREADS is not set
HAS_NO_THREADS=y
UCLIBC_HAS_STDIO_BUFSIZ_512=y
KERNEL_HEADERS="$SYS/usr/include"
CROSS_COMPILER_PREFIX="$CROSS"
RUNTIME_PREFIX="/"
DEVEL_PREFIX="/usr/"
CFG
    yes "" 2>/dev/null | make oldconfig > config.log 2>&1 || true
    for want in HAS_NO_THREADS=y UCLIBC_HAS_STDIO_BUFSIZ_512=y UCLIBC_FORMAT_FLAT_SEP_DATA=y; do
      grep -qx "$want" .config || { echo "not in .config: $want" >&2; exit 1; }
    done
    make -j"$JOBS" > build.log 2>&1 || { tail -n 30 build.log >&2; exit 1; }
    cp -a "$SYS" /out/sysroot && chmod -R u+w /out/sysroot
    make PREFIX=/out/sysroot install > install.log 2>&1 || { tail -n 30 install.log >&2; exit 1; }
    rm -f /out/sysroot/usr/lib/libpthread.a /out/sysroot/usr/lib/libthread_db.a   # the threaded ones
    cd / && rm -rf /out/build
    touch /out/sysroot/.stlx-$VER
  '
echo "uClibc-ng $ver without threads installed in $out/sysroot"
stamp_cc
