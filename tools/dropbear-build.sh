#!/bin/bash
# Build Dropbear's SSH client and key generator for the Atari ST as bFLT
# binaries, with the uClinux toolchain in the stlx-build container.
#
# Usage: tools/dropbear-build.sh [-f] [-H]
#            -> build/dropbear/dbclient, dropbearkey, curvetest, LICENSE
#   -f    build again even if nothing changed
#   -H    instead build curvetest for the PC and run it: the patch's C code
#         against the RFC test vectors; the assembly is checked on the ST by
#         tools/ssh-test.sh
#
# The tarball is downloaded into build/dropbear/ once and its sha256 checked
# against the one pinned below (matt.ucc.asn.au's SHA256SUM.asc, read
# 2026-12-27). userland/dropbear/patches/ is applied; the options are
# userland/dropbear/localoptions.h. The programs run through
# userland/ssh.c, which looks after the random seed; tools/mkroot.sh puts
# them into /usr/libexec. See project/reference/ssh.md.
#
# The build fails when a program needs more than one 32 KB block for data,
# bss and stack or more than a 128 KB block for its text: next to a shell and
# sl0 there is no larger one (project/reference/memory-on-4mb.md). Link-time
# optimisation is what keeps dbclient below that. It also fails when a program
# has Load-to-Ram set.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
ver=2026.95
sha=931b8ed5e8f5493951af656bf0e52164e7cc49a073f8942fabb580472680ad36
stack=16384
out=$bld/dropbear
force= host=
while getopts "fHh" opt; do
  case $opt in
    f) force=1 ;; H) host=1 ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
image=${STLX_IMAGE:-stlx-build}
cross=${CROSS_COMPILE:-m68k-atarist-uclinux-uclibc-}
mkdir -p "$out"
tarball=$out/dropbear-$ver.tar.bz2
[ -f "$tarball" ] || curl -fsSL -o "$tarball" "https://matt.ucc.asn.au/dropbear/releases/dropbear-$ver.tar.bz2"
echo "$sha  $tarball" | sha256sum -c --quiet - || { echo "checksum mismatch on $tarball" >&2; exit 1; }

"$here/tools/uclibc-build.sh"   # the C library without threads; also makes the container image
key=$(cat "$here"/tools/dropbear-build.sh "$here"/userland/dropbear/*.* "$here"/userland/dropbear/patches/* "$here"/tools/uclibc-build.sh | sha256sum)
if [ -z "$force$host" ] && [ "$(cat "$out/built" 2>/dev/null)" = "$key" ] && [ -f "$out/dbclient" ] && [ -f "$out/dropbearkey" ] && [ -f "$out/curvetest" ]; then
  echo "dropbear $ver: already in $out"
  exit 0
fi
[ -n "$host" ] || rm -f "$out/built"
podman run --rm --network none --userns=keep-id -v "$out:/out" -v "$xtools":/home/build/x-tools:ro \
  -v "$here/userland/dropbear:/dropbear:ro" -v "$bld/uclibc/sysroot:/sysroot:ro" \
  -e CROSS="$cross" -e VER="$ver" -e STACK="$stack" -e HOST="$host" -e JOBS="${JOBS:-$(nproc)}" "$image" bash -ec '
    w=/out/build${HOST:+-host}
    rm -rf $w && mkdir $w && cd $w
    tar xjf /out/dropbear-$VER.tar.bz2 --strip-components=1
    for p in /dropbear/patches/*.patch; do patch -s -p1 < "$p"; done
    cp /dropbear/localoptions.h .
    mkdir stlx && cp /dropbear/curvetest.c stlx/
    opts="--disable-zlib --disable-lastlog --disable-utmp --disable-utmpx --disable-wtmp --disable-wtmpx
      --disable-pututline --disable-pututxline --disable-harden --disable-syslog"
    INC="-I. -Isrc -Ilibtomcrypt/src/headers -Ilibtommath -DLOCALOPTIONS_H_EXISTS"
    if [ -n "$HOST" ]; then
      ./configure $opts > configure.out 2>&1 || { tail -n 20 configure.out >&2; exit 1; }
      make -j"$JOBS" PROGRAMS=dropbearkey > make.out 2>&1 || { tail -n 20 make.out >&2; exit 1; }
      gcc -O2 $INC -o curvetest stlx/curvetest.c libtomcrypt/libtomcrypt.a libtommath/libtommath.a
      exec ./curvetest 100000
    fi
    command -v ${CROSS}gcc >/dev/null || { echo "${CROSS}gcc not found: build the toolchain first (docker/README.md)" >&2; exit 2; }
    CC="${CROSS}gcc --sysroot=/sysroot -m68000 -msep-data -fno-common"
    # the -u options: see tools/userbuild.sh
    OPT="-Os -fomit-frame-pointer -flto -ffunction-sections -fdata-sections"
    LD="$OPT -static -Wl,--gc-sections -Wl,-elf2flt=-s$STACK -Wl,-move-rodata -Wl,-u,__mulsi3,-u,__divsi3,-u,__udivsi3,-u,__modsi3,-u,__umodsi3"
    ./configure --host=${CROSS%-} $opts --enable-static CC="$CC" AR=${CROSS}gcc-ar RANLIB=${CROSS}gcc-ranlib \
      CFLAGS="$OPT" LDFLAGS="$LD" \
      > configure.out 2>&1 || { tail -n 20 configure.out >&2; exit 1; }
    make -j"$JOBS" PROGRAMS="dbclient dropbearkey" > make.out 2>&1 || { grep -iE "error|undefined" make.out | head -n 20 >&2; exit 1; }
    $CC $INC $LD -o curvetest stlx/curvetest.c libtomcrypt/libtomcrypt.a libtommath/libtommath.a
    for p in dbclient dropbearkey curvetest; do
      [ "$(head -c 4 $p)" = bFLT ] || { echo "$p is not a bFLT binary" >&2; exit 1; }
      ${CROSS}flthdr -p $p > $p.hdr
      if grep -q Load-to-Ram $p.hdr; then echo "$p has the Load-to-Ram flag" >&2; exit 1; fi
      field() { echo $(($(sed -n "s/^ *$1: *\(0x[0-9a-f]*\).*/\1/p" $p.hdr))); }
      ram=$(( $(field "BSS End") - $(field "Data Start") + $(field "Stack Size") ))
      echo "$p: $(stat -c %s $p) bytes bFLT, data + bss + stack $ram bytes"
      text=$(field "Data Start")
      echo "  text $text bytes, loaded into one block, which its processes share"
      [ $text -le 131072 ] || { echo "$p needs a 256 KB block for its text" >&2; exit 1; }
      [ $ram -le 32768 ] || { echo "$p needs more than one 32 KB block" >&2; exit 1; }
      install -m 755 $p /out/$p
    done
    cp LICENSE /out/LICENSE
  '
[ -n "$host" ] || echo "$key" > "$out/built"
stamp_cc
