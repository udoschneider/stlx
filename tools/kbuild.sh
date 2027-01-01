#!/bin/bash
# Build one of the two Atari ST kernels and its initramfs in the stlx-build
# container.
#
# Usage: tools/kbuild.sh [-n] [make targets...]   default: vmlinux + vmlinux.bin
#   -n               the kernel with networking, NETLINUX.BIN, in
#                    build/kbuild-net; without -n the small one, VMLINUX.BIN,
#                    in build/kbuild-st
#   KBUILD_OUT=dir   output directory; a .config that is already there is
#                    used as it is
#   JOBS=n           parallel jobs (default: nproc)
#
# Both come from the same source and atarist_defconfig, which has networking;
# the small one switches CONFIG_NET off and nothing else. That leaves about
# 750 KB more memory and a 1 MB block at the prompt (the two-kernels item,
# project/workflow; tools/release-test.sh checks it).
#
# The kernel is compiled with the crosstool-ng m68k uClinux toolchain from the
# stlx-xtools volume (docker/README.md), not with Debian's m68k-linux-gnu gcc
# that is also in the image: GCC's m68k/linux.h hard-codes STRICT_ALIGNMENT to
# 0, so that compiler merges byte stores into long stores at odd addresses,
# which a 68000 answers with an address error (first seen in
# pcpu_dump_alloc_info's "--------" initialiser). The uClinux toolchain
# carries nugget-linux's one-line gcc patch that lets -mstrict-align win.
# The first /init is assembled here as well and packed as a flat binary with
# tools/mkbflt.py; CONFIG_INITRAMFS_SOURCE is pointed at the generated list so
# the cpio is built into the kernel.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
src=${LINUX_DIR:-$here/build/linux}
net=n def=$bld/kbuild-st
if [ "${1:-}" = -n ]; then net=y def=$bld/kbuild-net; shift; fi
out=${KBUILD_OUT:-$def}
own=${KBUILD_OUT:+1}
jobs=${JOBS:-$(nproc)}
image=${STLX_IMAGE:-stlx-build}
mkdir -p "$out"

if ! podman image exists "$image"; then
  echo "building container image $image (once; builds crosstool-ng)"
  podman build -t "$image" "$here/docker"
fi

sed "s|@OUT@|/out|g" "$here/initramfs/initramfs.list.in" > "$out/initramfs.list"

cross=${CROSS_COMPILE:-m68k-atarist-uclinux-uclibc-}
podman run --rm --userns=keep-id \
  -v "$src:/src/linux" -v "$out:/out" -v "$xtools":/home/build/x-tools:ro \
  -e CROSS="$cross" -e NET="$net" -e OWN="$own" \
  -v "$here/initramfs:/initramfs:ro" -v "$here/tools:/tools:ro" \
  "$image" bash -ec '
    cd /src/linux
    command -v ${CROSS}gcc >/dev/null || { echo "${CROSS}gcc not found: build the toolchain first (docker/README.md)" >&2; exit 2; }
    K="make O=/out ARCH=m68k CROSS_COMPILE=$CROSS"
    # first /init: no libc, position independent, wrapped as bFLT
    # (only assembled: all addressing is pc-relative, so nothing to link)
    ${CROSS}gcc -m68000 -c -o /out/init.o /initramfs/init.S
    ${CROSS}objcopy -O binary -j .text /out/init.o /out/init.bin
    python3 -I /tools/mkbflt.py /out/init.bin /out/init.bflt
    has_net() { if grep -q "^CONFIG_NET=y$" /out/.config; then echo y; else echo n; fi; }
    if [ ! -f /out/.config ] || [ arch/m68k/configs/atarist_defconfig -nt /out/.config ] ||
       { [ -z "$OWN" ] && [ "$(has_net)" != "$NET" ]; }; then
      $K atarist_defconfig >/dev/null
      if [ "$NET" = n ]; then
        scripts/config --file /out/.config --disable NET
        $K olddefconfig >/dev/null
      fi
      [ "$(has_net)" = "$NET" ] || { echo "CONFIG_NET did not become $NET" >&2; exit 1; }
    fi
    if ! grep -q "^CONFIG_INITRAMFS_SOURCE=\"/out/initramfs.list\"$" /out/.config; then
      scripts/config --file /out/.config --set-str INITRAMFS_SOURCE /out/initramfs.list
      $K olddefconfig >/dev/null
    fi
    $K -j'"$jobs"' "$@"
    if [ -f /out/vmlinux ]; then
      ${CROSS}objcopy -O binary /out/vmlinux /out/vmlinux.bin
      ${CROSS}size /out/vmlinux
      printf "vmlinux.bin: %d bytes, loads at 0x%x\n" $(stat -c %s /out/vmlinux.bin) \
        $(grep ^CONFIG_KERNELBASE= /out/.config | cut -d= -f2)
    fi
  ' -- "${@:-vmlinux}"
stamp_cc
