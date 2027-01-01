#!/bin/bash
# Build the TOS-side kernel loader (loader/) in the stlx-build container, once
# as LINUX.TTP and once as NETLINUX.TTP, which differ in the names of the config
# file and the kernel they take by default.
#
# Usage: tools/ttpbuild.sh                 -> build/loader/LINUX.TTP and NETLINUX.TTP
#   TTP_OUT=dir   output directory (default build/loader)
#
# No TOS toolchain is installed, so the uClinux gcc builds it: -mpcrel makes
# every code and data reference pc-relative, the image is linked flat at 0
# (loader/ttp.ld) and tools/mkprg.py prepends the 28-byte GEMDOS header
# with an empty relocation table. The build fails on any absolute
# relocation (R_68K_32) left in the linked program, which a pointer in
# initialised data or a program past the 32 KB pc-relative reach would
# produce; neither is allowed in the loader.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
out=${TTP_OUT:-$bld/loader}
image=${STLX_IMAGE:-stlx-build}
cross=${CROSS_COMPILE:-m68k-atarist-uclinux-uclibc-}
mkdir -p "$out"

if ! podman image exists "$image"; then
  echo "building container image $image (once; builds crosstool-ng)"
  podman build -t "$image" "$here/docker"
fi

podman run --rm --userns=keep-id \
  -v "$out:/out" -v "$xtools":/home/build/x-tools:ro -e CROSS="$cross" \
  -v "$here/loader:/loader:ro" -v "$here/tools:/tools:ro" \
  "$image" bash -ec '
    cd /out
    command -v ${CROSS}gcc >/dev/null || { echo "${CROSS}gcc not found: build the toolchain first (docker/README.md)" >&2; exit 2; }
    # -Wno-array-bounds: the TOS system variables live at fixed low addresses
    CF="-m68000 -mpcrel -Os -ffreestanding -fno-builtin -nostdlib -fomit-frame-pointer -fno-tree-loop-distribute-patterns -Wall -Wextra -Wno-array-bounds"
    ${CROSS}gcc $CF -c /loader/start.S -o start.o
    build() { # name, define
    ${CROSS}gcc $CF $2 -c /loader/linux.c -o linux.o
    # ld, not the gcc driver: the uClinux driver links through elf2flt
    ${CROSS}ld.real -T /loader/ttp.ld -q --no-warn-rwx-segments -o linux.elf start.o linux.o "$(${CROSS}gcc $CF -print-libgcc-file-name)"
    if ${CROSS}readelf -r linux.elf | grep -q "R_68K_32\b"; then
      echo "$1 would need relocations:" >&2
      ${CROSS}readelf -r linux.elf | grep "R_68K_32\b" >&2
      exit 1
    fi
    python3 -I /tools/mkprg.py linux.elf "$1"
    ${CROSS}size linux.elf
    }
    build NETLINUX.TTP -DNET
    build LINUX.TTP ""
  '
stamp_cc
