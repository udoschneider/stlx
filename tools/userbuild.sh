#!/bin/bash
# Build the user-space programs in userland/ with the uClinux toolchain in
# the stlx-build container, as bFLT binaries for the no-MMU kernel.
#
# Usage: tools/userbuild.sh                -> build/userland/<name> per userland/<name>.c
#   USER_OUT=dir   output directory (default build/userland)
#
# The gcc driver of the crosstool-ng m68k uClinux toolchain links through
# elf2flt, so a static link produces a bFLT executable with uClibc-ng. The
# toolchain was built with -msep-data (docker/build-toolchain.sh), so user
# programs are compiled with it too. The -u options are nugget-linux's cure
# for "relocation truncated to fit: R_68K_PC16" out of libgcc: on the 68000
# its division helpers call each other with 16-bit pc-relative branches, so
# they must be pulled into the link together and end up adjacent, instead of
# being dragged in one by one from wherever uClibc first needs them.
# The build fails when the result does not start with the bFLT magic.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
out=${USER_OUT:-$bld/userland}
image=${STLX_IMAGE:-stlx-build}
cross=${CROSS_COMPILE:-m68k-atarist-uclinux-uclibc-}
mkdir -p "$out"

if ! podman image exists "$image"; then
  echo "building container image $image (once; builds crosstool-ng)"
  podman build -t "$image" "$here/docker"
fi

"$here/tools/uclibc-build.sh"   # the C library without threads, build/uclibc/sysroot

podman run --rm --userns=keep-id \
  -v "$out:/out" -v "$xtools":/home/build/x-tools:ro -e CROSS="$cross" \
  -v "$here/userland:/userland:ro" -v "$bld/uclibc/sysroot:/sysroot:ro" \
  "$image" bash -ec '
    cd /out
    command -v ${CROSS}gcc >/dev/null || { echo "${CROSS}gcc not found: build the toolchain first (docker/README.md)" >&2; exit 2; }
    for src in /userland/*.c; do
      name=$(basename "$src" .c)
      # a program without the C library says so ("stlx-build: nostdlib")
      bare=
      if grep -q "stlx-build: nostdlib" "$src"; then bare="-nostdlib -ffreestanding"; fi
      ${CROSS}gcc --sysroot=/sysroot $bare -m68000 -msep-data -fno-common -Os -static -Wall -Wextra \
        -Wl,-elf2flt -Wl,-move-rodata \
        -Wl,-u,__mulsi3,-u,__divsi3,-u,__udivsi3,-u,__modsi3,-u,__umodsi3 \
        -o "$name" "$src"
      rm -f "$name.gdb"
      [ "$(head -c 4 "$name")" = "bFLT" ] || { echo "$name is not a bFLT binary" >&2; exit 1; }
      printf "%s: %d bytes bFLT\n" "$name" "$(stat -c %s "$name")"
    done
  '
stamp_cc
