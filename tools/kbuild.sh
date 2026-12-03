#!/bin/bash
# Build the Atari ST kernel and its initramfs in the stlx-build container.
#
# Usage: tools/kbuild.sh [make targets...]        default: vmlinux + vmlinux.bin
#   KBUILD_OUT=dir   output directory (default build/kbuild-st)
#   JOBS=n           parallel jobs (default: nproc)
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
src=${LINUX_DIR:-$here/build/linux}
out=${KBUILD_OUT:-$here/build/kbuild-st}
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
  -v "$src:/src/linux" -v "$out:/out" -v stlx-xtools:/home/build/x-tools:ro \
  -e CROSS="$cross" \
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
    if [ ! -f /out/.config ] || [ arch/m68k/configs/atarist_defconfig -nt /out/.config ]; then
      $K atarist_defconfig >/dev/null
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
