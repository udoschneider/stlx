#!/bin/bash
# Build BusyBox for the Atari ST root as a bFLT binary with the uClinux
# toolchain in the stlx-build container, and print what it costs.
#
# Usage: tools/busybox-build.sh [options]       -> build/busybox/busybox, busybox.links
#   -s KB     bFLT stack size in KB (default 16: hush, vi and the whole
#             tools/shell-test.sh sequence ran on 8 KB, nugget-linux ships
#             10 KB, and a no-MMU stack overflow is silent corruption, so
#             twice the bracket; with the C library without threads data +
#             bss + stack still fits one 32 KB block per process)
#   -c        also build a second copy without vi into build/busybox-novi and
#             print the text size of both (the cost of the editor)
#   -o DIR    output directory (default build/busybox)
#   -f FRAG   a second fragment applied after userland/busybox.frag (its lines
#             win), for a BusyBox with more applets in its own output
#             directory: tools/build-all.sh builds the installer's with
#             -f userland/busybox-install.frag -o build/busybox-install
#
# The tarball (BusyBox 1.36.1) is downloaded into build/busybox-src/ once and
# its sha256 checked against the one pinned below (busybox.net's .sha256 file,
# verified 2026-12-03); a mismatch stops the build;
# userland/busybox-patches/ is applied to it. The configuration is
# "allnoconfig" plus userland/busybox.frag (KCONFIG_ALLCONFIG), so every
# applet is a line in that file. The result is busybox_unstripped (a bFLT
# cannot be stripped, elf2flt already did that); its flags must not include
# Load-to-Ram, or the kernel would copy the text into RAM even from the
# initramfs where it could map it in place: the build fails if they do.
#
# Printed at the end (and kept in build/busybox/report.txt for tools/shell-test.sh):
#   text / data / bss      from the ELF elf2flt leaves behind (.gdb)
#   per-process RAM        data + bss + stack: one contiguous power-of-two
#                          block per running process (binfmt_flat), and the
#                          order of that block
#   ext2 paper check       text + 3 x data block + 200 KB against the
#                          1440 KB MemAvailable the console item measured:
#                          whether an ext2 root, where the text is loaded
#                          once and shared, can run "dmesg | head" at all
#                          (project/workflow/completed/20261204_busybox_userland.md)
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
ver=1.36.1
sha=b8cc24c9574d809e7279c3be349795c5d5ceb6fdf19ca709f80cde50e47de314
srcdir=$here/build/busybox-src
out=$bld/busybox
stack_kb=16
compare=
frag=
while getopts "s:co:f:h" opt; do
  case $opt in
    s) stack_kb=$OPTARG ;; c) compare=1 ;; o) out=$OPTARG ;; f) frag=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
image=${STLX_IMAGE:-stlx-build}
cross=${CROSS_COMPILE:-m68k-atarist-uclinux-uclibc-}
jobs=${JOBS:-$(nproc)}
mkdir -p "$out" && out=$(cd "$out" && pwd)   # absolute: podman takes a relative path for a volume name

# the source: its own directory under build/, nothing else in it
tarball=$srcdir/busybox-$ver.tar.bz2
mkdir -p "$srcdir"
if [ ! -f "$tarball" ]; then
  echo "fetching busybox-$ver.tar.bz2"
  curl -fsSL -o "$tarball" "https://busybox.net/downloads/busybox-$ver.tar.bz2"
fi
echo "$sha  $tarball" | sha256sum -c --quiet - || { echo "checksum mismatch on $tarball" >&2; exit 1; }
# unpacked and patched afresh whenever userland/busybox-patches changes
patches=("$here"/userland/busybox-patches/*.patch)
patched=$(cat "${patches[@]}" | sha256sum | cut -d' ' -f1)
if [ "$(cat "$srcdir/busybox-$ver/.stlx-patches" 2>/dev/null)" != "$patched" ]; then
  tmp=$(mktemp -d "$srcdir/unpack.XXXXXX")
  tar -C "$tmp" -xjf "$tarball"
  for p in "${patches[@]}"; do patch -s -d "$tmp/busybox-$ver" -p1 < "$p"; done
  echo "$patched" > "$tmp/busybox-$ver/.stlx-patches"
  rm -rf "$srcdir/busybox-$ver"
  mv "$tmp/busybox-$ver" "$srcdir/busybox-$ver"
  rmdir "$tmp"
fi

if ! podman image exists "$image"; then
  echo "building container image $image (once; builds crosstool-ng)"
  podman build -t "$image" "$here/docker"
fi

"$here/tools/uclibc-build.sh"   # the C library without threads, build/uclibc/sysroot

build() { # output dir, extra fragment lines, "check" to verify every fragment line survived
  local o=$1 extra=$2 check=${3:-}
  mkdir -p "$o"
  printf '%s\n' "$extra" > "$o/extra.frag"
  podman run --rm --userns=keep-id \
    -v "$srcdir/busybox-$ver:/src/busybox:ro" -v "$o:/out" \
    -v "$xtools":/home/build/x-tools:ro -v "$here/userland:/userland:ro" \
    -v "$here/tools:/tools:ro" -v "$bld/uclibc/sysroot:/sysroot:ro" -e CROSS="$cross" -e STACK=$((stack_kb * 1024)) -e JOBS="$jobs" \
    "$image" bash -ec '
      command -v ${CROSS}gcc >/dev/null || { echo "${CROSS}gcc not found: build the toolchain first (docker/README.md)" >&2; exit 2; }
      cd /src/busybox
      cat /userland/busybox.frag /out/extra.frag > /out/all.frag
      M="make O=/out ARCH=m68k CROSS_COMPILE=$CROSS"
      rm -f /out/.config
      # the kconfig of BusyBox resets a KCONFIG_ALLCONFIG fragment in its second
      # allnoconfig pass, so splice the fragment into the all-no .config and
      # let oldconfig settle the dependencies (nugget-linux does the same)
      $M allnoconfig >/out/config.log 2>&1
      python3 -I /tools/splice-config.py /out/.config /out/all.frag
      yes "" | $M oldconfig >>/out/config.log 2>&1
      # every line of the fragment must have survived; a misspelt or
      # unsatisfied symbol would be dropped silently otherwise (not checked
      # for the comparison build, whose switched-off applet takes its
      # FEATURE_ lines with it)
      if [ -n "$CHECK" ]; then
        missing=0
        while IFS= read -r line; do
          case $line in ""|"#"*) continue ;; esac
          grep -qxF -- "$line" /out/.config || { echo "not in .config: $line" >&2; missing=1; }
        done < /out/all.frag.effective
        [ $missing -eq 0 ] || exit 1
      fi
      $M -j"$JOBS" busybox_unstripped busybox.links > /out/make.log 2>&1 || { tail -n 30 /out/make.log >&2; exit 1; }
      cd /out
      [ "$(head -c 4 busybox_unstripped)" = "bFLT" ] || { echo "busybox_unstripped is not a bFLT binary" >&2; exit 1; }
      ${CROSS}flthdr -s "$STACK" busybox_unstripped >/dev/null
      cp -f busybox_unstripped busybox
      if ${CROSS}flthdr -p busybox | grep -q "Load-to-Ram"; then
        echo "busybox has the Load-to-Ram flag: its text could not be mapped in place" >&2
        ${CROSS}flthdr -p busybox >&2; exit 1
      fi
      ${CROSS}size busybox_unstripped.gdb | tail -n 1 > size.txt
      ${CROSS}flthdr -p busybox > flthdr.txt
    '
}

extra=
if [ -n "$frag" ]; then
  [ -f "$frag" ] || { echo "no fragment $frag" >&2; exit 2; }
  extra=$(cat "$frag")
fi
build "$out" "$extra" check
if [ -n "$compare" ]; then
  build "$out-novi" "$extra
# CONFIG_VI is not set"
fi

report() { # dir, label -> prints the lines, sets r_text and r_block
  local d=$1 label=$2 text data bss ds be st per order=0 block
  read -r text data bss _ < "$d/size.txt"
  ds=$(awk '/Data Start/{print strtonum($3)}' "$d/flthdr.txt")
  be=$(awk '/BSS End/{print strtonum($3)}' "$d/flthdr.txt")
  st=$(awk '/Stack Size/{print strtonum($3)}' "$d/flthdr.txt")
  per=$((be - ds + st))
  block=4096; while [ $block -lt $per ]; do block=$((block * 2)); order=$((order + 1)); done
  printf '%s: %s bytes bFLT, %d applets\n' "$label" "$(stat -c %s "$d/busybox")" "$(wc -l < "$d/busybox.links")"
  printf '  text %d, data %d, bss %d (ELF)\n' "$text" "$data" "$bss"
  printf '  per-process RAM: data + bss %d + stack %d = %d bytes -> one %d KB block (order %d)\n' \
    $((be - ds)) "$st" "$per" $((block / 1024)) "$order"
  r_text=$text r_block=$block
}
{
report "$out" "${frag:+installer }busybox"
text=$r_text block=$r_block
if [ -n "$compare" ]; then
  report "$out-novi" "busybox without vi"
  printf '  vi costs %d bytes of text\n' $((text - r_text))
fi
# the ext2 paper check: hush and the two processes "dmesg | head" starts, one text
need=$((text + 3 * block + 200 * 1024))
avail=$((1440 * 1024))
if [ $need -le $avail ]; then
  printf 'ext2 paper check: %d text + 3 x %d block + 200 KB = %d KB <= 1440 KB MemAvailable: pass\n' "$text" "$block" $((need / 1024))
else
  printf 'ext2 paper check: %d text + 3 x %d block + 200 KB = %d KB > 1440 KB MemAvailable: fails on paper\n' "$text" "$block" $((need / 1024))
fi
} | tee "$out/report.txt"
stamp_cc
