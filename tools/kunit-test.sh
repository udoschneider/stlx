#!/bin/bash
# The kernel's own tests (KUnit and the older self-tests), to compare two
# compilers: build a kernel with them for 14 MB and boot it in Hatari.
#
# Usage: tools/kunit-test.sh [-n] [1|2]
#   1        numbers, bitmaps, trees, division, checksums, crypto
#   2        printf, scanf, strings, memory, sorting and the rest (default)
#   -n       build only
#   STLX_CC  the compiler (tools/cc.sh); JOBS=n parallel jobs of the build
#   FRAMES=n give up after n frames (default 6000000; group 2 needs 15 minutes
#            here, the checksums of group 1 an hour)
#
# The results are in $bld/kunit-N/boot.log. Compare those of two compilers
# with the script linux-log.py of gcc-68k (bench/): what matters is that they are the same, since a
# few tests fail on this configuration with every compiler. The selection of
# tests is the one of joolzg's bench/linux.sh (gcc-68k), at -Os like our
# kernels.
#
# Exit status: 0 it ran to the end; 1 it did not; 2 setup or build.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
only=
while getopts "nh" opt; do
  case $opt in
    n) only=1 ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
shift $((OPTIND - 1))
group=${1:-2}
case $group in
  1) tests="CRC_KUNIT_TEST CRYPTO_LIB_AES_CBC_MACS_KUNIT_TEST TEST_BITMAP TEST_DIV64 TEST_MULDIV64 TEST_IDA TEST_XARRAY
       TEST_MAPLE_TREE TEST_RHASHTABLE INT_POW_KUNIT_TEST INT_SQRT_KUNIT_TEST BITOPS_KUNIT ATOMIC64_SELFTEST" ;;
  2) tests="BASE64_KUNIT BITFIELD_KUNIT BITOPS_KUNIT CHECKSUM_KUNIT CMDLINE_KUNIT_TEST CPUMASK_KUNIT_TEST FAT_KUNIT_TEST
       GCD_KUNIT_TEST GLOB_KUNIT_TEST HASH_KUNIT_TEST HASHTABLE_KUNIT_TEST INPUT_KUNIT_TEST INT_LOG_KUNIT_TEST
       INT_POW_KUNIT_TEST INT_SQRT_KUNIT_TEST IS_SIGNED_TYPE_KUNIT_TEST KFIFO_KUNIT_TEST LIST_KUNIT_TEST
       LIST_PRIVATE_KUNIT_TEST MEMCPY_KUNIT_TEST MIN_HEAP_KUNIT_TEST OVERFLOW_KUNIT_TEST PACKING_KUNIT_TEST
       POLYNOMIAL_KUNIT_TEST PRANDOM_KUNIT_TEST PRIME_NUMBERS_KUNIT_TEST PRINTF_KUNIT_TEST RATELIMIT_KUNIT_TEST
       RATIONAL_KUNIT_TEST RESOURCE_KUNIT_TEST SCANF_KUNIT_TEST SEQ_BUF_KUNIT_TEST SIPHASH_KUNIT_TEST SLUB_KUNIT_TEST
       STACKINIT_KUNIT_TEST STRING_HELPERS_KUNIT_TEST STRING_KUNIT_TEST UTIL_MACROS_KUNIT UUID_KUNIT_TEST XOR_KUNIT_TEST
       RAID6_PQ_KUNIT_TEST EXEC_KUNIT_TEST USERCOPY_KUNIT_TEST LONGEST_SYM_KUNIT_TEST DIMLIB_KUNIT_TEST
       ATOMIC64_SELFTEST TEST_HEXDUMP TEST_KSTRTOX TEST_LIST_SORT TEST_SORT TEST_MULDIV64 TEST_UUID TEST_MEMCAT_P
       TEST_PARMAN TEST_OBJAGG TEST_REF_TRACKER TEST_STATIC_KEYS" ;;
  *) echo "kunit-test: group 1 or 2" >&2; exit 2 ;;
esac
out=$bld/kunit-$group
mkdir -p "$out" || exit 2
podman run --rm --userns=keep-id -v "$here/build/linux:/src/linux" -v "$out:/out" -v "$xtools":/home/build/x-tools:ro \
  -e TESTS="$(echo $tests)" "${STLX_IMAGE:-stlx-build}" bash -ec '
    cd /src/linux; K="make O=/out ARCH=m68k CROSS_COMPILE=m68k-atarist-uclinux-uclibc-"; C="scripts/config --file /out/.config"
    $K atarist_defconfig
    $C --disable NET --set-val RAMSIZE 0xDF8000 --enable MODULES --disable SLUB_TINY --enable CRYPTO \
       --enable CRC_ENABLE_ALL_FOR_KUNIT --enable CRYPTO_LIB_ENABLE_ALL_FOR_KUNIT --enable KUNIT --enable RUNTIME_TESTING_MENU \
       --enable DEBUG_KERNEL --enable PACKING --set-val LOG_BUF_SHIFT 17 --set-val KUNIT_DEFAULT_TIMEOUT 30000 \
       --set-str KUNIT_DEFAULT_FILTER "speed>slow" --enable KUNIT_TEST
    for t in $TESTS; do $C --enable $t; done
    $K olddefconfig' > "$out/config.log" 2>&1 || { tail -20 "$out/config.log" >&2; exit 2; }
KBUILD_OUT=$out "$here/tools/kbuild.sh" > "$out/make.log" 2>&1 || { tail -20 "$out/make.log" >&2; exit 2; }
[ -z "$only" ] || exit 0
"$here/tools/hatari-boot.sh" -k "$out/vmlinux.bin" -r 14 -n "${FRAMES:-6000000}" -l "$out/boot.log" > "$out/result" 2>&1
st=$?
ok=$(grep -caE '^ *ok ' "$out/boot.log") bad=$(grep -caE '^ *not ok ' "$out/boot.log")
echo "group $group, $(cat "$bld/COMPILER"): $ok ok, $bad not ok"
grep -aE '^ *not ok ' "$out/boot.log"
[ $st -eq 0 ] && grep -qa 'stlx init: done' "$out/boot.log" || { echo "== it did not run to the end; see $out/boot.log" >&2; exit 1; }
