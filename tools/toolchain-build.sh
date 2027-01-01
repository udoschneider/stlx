#!/bin/bash
# Build a cross toolchain (crosstool-ng: gcc, binutils, uClibc-ng, elf2flt)
# into its podman volume. About 20 minutes; once per machine and compiler.
#
# Usage: tools/toolchain-build.sh [-f] [stock|gcc68k]      default: $STLX_CC, or stock
#   stock    GCC 16.2.0 with docker/patches/, into the volume stlx-xtools
#   gcc68k   the same plus joolzg's patches for the 68000
#            (https://github.com/joolzg/gcc-68k) at the commit in
#            docker/gcc68k/COMMIT, checked against docker/gcc68k/SHA256SUMS,
#            into the volume stlx-xtools-gcc68k
#   -f       build although the volume already holds a toolchain
#   JOBS=n   parallel jobs (default: nproc)
#
# Everything then builds with the second one when STLX_CC=gcc68k is set
# (tools/cc.sh). The patches are fetched and not committed here.
# The log is build/toolchain-work[-gcc68k]/toolchain/build.log.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
force=
if [ "${1:-}" = -h ]; then sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0; fi
if [ "${1:-}" = -f ]; then force=1; shift; fi
cc=${1:-${STLX_CC:-stock}}
image=${STLX_IMAGE:-stlx-build}
case $cc in
  stock)  volume=stlx-xtools work=$here/build/toolchain-work ;;
  gcc68k) volume=stlx-xtools-gcc68k work=$here/build/toolchain-work-gcc68k ;;
  *) echo "toolchain-build: no compiler \"$cc\" (stock or gcc68k)" >&2; exit 2 ;;
esac
podman image exists "$image" || podman build -t "$image" "$here/docker"
podman volume exists "$volume" || podman volume create "$volume" >/dev/null
podman volume exists stlx-src || podman volume create stlx-src >/dev/null
if [ -z "$force" ] && podman run --rm -v "$volume:/x:ro" "$image" \
     bash -c 'ls /x/*/bin/*-gcc >/dev/null 2>&1'; then
  echo "$volume already holds a toolchain; -f builds it again"; exit 0
fi

# the patch directory crosstool-ng gets: ours, then theirs, in name order
patches=$work/patches pkgversion=
rm -rf "$patches"; mkdir -p "$patches"
cp -r "$here/docker/patches/." "$patches/"
if [ "$cc" = gcc68k ]; then
  read -r repo commit < "$here/docker/gcc68k/COMMIT"
  src=$work/gcc-68k
  if [ "$(git -C "$src" rev-parse HEAD 2>/dev/null)" != "$commit" ]; then
    rm -rf "$src"; mkdir -p "$src"; git -C "$src" init -q
    git -C "$src" fetch -q --depth 1 "https://github.com/$repo" "$commit"
    git -C "$src" checkout -q FETCH_HEAD
  fi
  (cd "$src" && sha256sum -c --quiet "$here/docker/gcc68k/SHA256SUMS")
  [ "$(ls "$src"/patches/*.patch | wc -l)" = "$(wc -l < "$here/docker/gcc68k/SHA256SUMS")" ] ||
    { echo "toolchain-build: other patches than in docker/gcc68k/SHA256SUMS" >&2; exit 1; }
  pkgversion="gcc-68k ${commit:0:7}"   # shows in gcc --version and the kernel banner
  cp "$src"/patches/*.patch "$patches/gcc/16.2.0/"
fi
echo "building $cc into $volume (log: $work/toolchain/build.log)"
podman run --rm --userns=keep-id -v "$volume:/home/build/x-tools" -v stlx-src:/home/build/src \
  -v "$work:/home/build/work" -v "$here/docker:/scripts:ro" -v "$patches:/patches:ro" \
  -e JOBS="${JOBS:-$(nproc)}" -e PKGVERSION="$pkgversion" "$image" /scripts/build-toolchain.sh
podman run --rm -v "$volume:/home/build/x-tools:ro" "$image" m68k-atarist-uclinux-uclibc-gcc --version | head -1
