# Which compiler builds stlx. Sourced by the build and test scripts, after
# they set $here. STLX_CC picks it; without it nothing changes:
#   stock    GCC 16.2.0 (volume stlx-xtools), output under build/
#   gcc68k   the same with joolzg's patches for the 68000 (volume
#            stlx-xtools-gcc68k), output under build/gcc68k/
# tools/toolchain-build.sh makes the volumes. Sets
#   xtools   the podman volume with the toolchain
#   bld      the root of everything that the compiler had a part in. Sources
#            and EmuTOS stay in build/, shared.
#   stamp_cc a function for the end of a build script: writes the compiler's
#            own version line to $bld/COMPILER
case ${STLX_CC:-stock} in
  stock)  xtools=stlx-xtools bld=$here/build ;;
  gcc68k) xtools=stlx-xtools-gcc68k bld=$here/build/gcc68k ;;
  *) echo "STLX_CC=$STLX_CC: no such compiler (stock or gcc68k; tools/cc.sh)" >&2; exit 2 ;;
esac
mkdir -p "$bld"
stamp_cc() {
  podman run --rm -v "$xtools":/home/build/x-tools:ro "${STLX_IMAGE:-stlx-build}" \
    "${CROSS_COMPILE:-m68k-atarist-uclinux-uclibc-}gcc" --version | head -n 1 > "$bld/COMPILER"
}
