#!/bin/bash
# The serial check in Hatari: the modem port (ttyS0, the MFP USART driver)
# connected to a pty on the host, a random file sent host->ST and another
# ST->host at 19200 8N1, the CRC-32 of each compared on both ends.
#
# Usage: tools/serial-test.sh [options]
#   -d DIR    work directory (default build/serial-test): root/, disk.img,
#             run.log (Hatari), xfer.log (the host side), from-st.bin
#   -n BYTES  size of each transfer (default 65536)
#   -L        the login check instead: the ext2 root of tools/mkroot.sh -e
#             booted with getty=ttyS0, tools/serial-login.py logs in as root
#             from the pty, runs stty (expects 19200) and a command, and
#             powers off
#   -C        RTS/CTS on the ST side (Hatari passes no RTS to the host and
#             reports CTS on, so this checks only that the flag does no harm)
#   -m MACH   Hatari machine (default megaste), -c CLOCK (16), -r RAM MB (4)
#   -o OPTS   loader options (default "cpu=16 cache=on")
#   -k FILE   kernel (default build/kbuild-st/vmlinux.bin)
#
# The ST side is userland/sertest.c as /init on an ACSI root, with the file
# it sends as /RAND.BIN; the host side is tools/serial-xfer.py on a pty
# whose slave Hatari opens with --rs232-in and --rs232-out (the path must
# exist before Hatari starts). Hatari reads the next host byte only after
# the ST has read the last one, and the transmitter is always ready, so this
# checks the driver's protocol and data path, not timing: no overruns, no
# baud pacing. The real line is the Mega STE run in the item's notes.
#
# Exit status: 0 both directions matched (with -L: logged in, stty said
# 19200, the command ran); 1 a CRC differs or data is short;
# 2 setup error; 3 the boot or sertest failed (see run.log).
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
dir=$bld/serial-test
bytes=65536 crtscts= login= machine=megaste clock=16 ram=4 opts="cpu=16 cache=on"
kernel=$bld/kbuild-st/vmlinux.bin
while getopts "d:n:CLm:c:r:o:k:h" opt; do
  case $opt in
    d) dir=$OPTARG ;; n) bytes=$OPTARG ;; C) crtscts=1 ;; L) login=1 ;; m) machine=$OPTARG ;;
    c) clock=$OPTARG ;; r) ram=$OPTARG ;; o) opts=$OPTARG ;; k) kernel=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done

ttp=$bld/loader/LINUX.TTP
sertest=$bld/userland/sertest
for f in "$kernel" "$ttp" "$sertest"; do
  [ -f "$f" ] || { echo "missing $f (tools/kbuild.sh, tools/ttpbuild.sh, tools/userbuild.sh)" >&2; exit 2; }
done
dir=$(mkdir -p "$dir" && cd "$dir" && pwd) || exit 2

if [ -n "$login" ]; then
  # the root the installer writes, with its nodes (ttyS0 among them)
  rm -rf "$dir/boot" && mkdir -p "$dir/boot" || exit 2
  cp "$ttp" "$dir/boot/LINUX.TTP" && cp "$kernel" "$dir/boot/VMLINUX.BIN" || exit 2
  printf '#Z 01 C:\\LINUX.TTP@\r\n' > "$dir/boot/EMUDESK.INF"
  "$here/tools/mkroot.sh" -e "$dir" > "$dir/stage.txt" || exit 2
  "$here/tools/mkacsi-image.sh" -n "$dir/nodes" "$dir/disk.img" "$dir/boot" "$dir/root" > /dev/null || exit 2
  pty=$dir/pty
  rm -f "$pty"
  python3 -I "$here/tools/serial-login.py" --pty "$pty" > "$dir/login.log" 2>&1 &
  drv=$!
  for _ in $(seq 50); do [ -L "$pty" ] && break; sleep 0.1; done
  [ -L "$pty" ] || { echo "serial-login.py did not create $pty" >&2; cat "$dir/login.log" >&2; exit 2; }
  echo "== Hatari ($machine, $clock MHz${opts:+, $opts}): login over ttyS0"
  HATARI_OPTS="--rs232-in $pty --rs232-out $pty" \
    "$here/tools/hatari-ttp-boot.sh" -I "$dir/disk.img" -R -n 60000 -l "$dir/run.log" \
      -m "$machine" -c "$clock" -r "$ram" ${opts:+-o "$opts"} -- \
      console=nfcon debug=nfcon root=/dev/acsi0p2 rw rdinit=/none init=/init getty=ttyS0 > /dev/null
  boot=$?
  wait "$drv"
  ls=$?
  grep "^stlx init:\|atarist-mfp-serial" "$dir/run.log"
  grep -v "^serial-login: pty" "$dir/login.log"
  [ $boot -eq 0 ] || { echo "the boot failed (hatari-ttp-boot.sh exit $boot); see $dir/run.log" >&2; exit 3; }
  [ $ls -eq 0 ] || { echo "== login: FAILED" >&2; exit 1; }
  echo "== login: passed"
  exit 0
fi

rm -rf "$dir/boot" "$dir/root"
mkdir -p "$dir/boot" "$dir/root/dev" "$dir/root/proc" || exit 2
cp "$ttp" "$dir/boot/LINUX.TTP" && cp "$kernel" "$dir/boot/VMLINUX.BIN" || exit 2
printf '#Z 01 C:\\LINUX.TTP@\r\n' > "$dir/boot/EMUDESK.INF"
cp "$sertest" "$dir/root/init" && chmod 755 "$dir/root/init" || exit 2
head -c "$bytes" /dev/urandom > "$dir/root/RAND.BIN"
"$here/tools/mkacsi-image.sh" "$dir/disk.img" "$dir/boot" "$dir/root" > /dev/null || exit 2

# -n and -C reach sertest as init's arguments: the kernel hands init the
# words after a second "--" (the loader passes everything after its own
# "--" through and appends stlxdir=, where sertest's getopt stops)
initargs=
[ "$bytes" = 65536 ] || initargs="-r $bytes"
[ -z "$crtscts" ] || initargs="$initargs -c"

pty=$dir/pty
rm -f "$pty"
python3 -I "$here/tools/serial-xfer.py" --pty "$pty" --expect "$dir/root/RAND.BIN" \
  --save "$dir/from-st.bin" --wait 900 > "$dir/xfer.log" 2>&1 &
xfer=$!
for _ in $(seq 50); do [ -L "$pty" ] && break; sleep 0.1; done
[ -L "$pty" ] || { echo "serial-xfer.py did not create $pty" >&2; cat "$dir/xfer.log" >&2; exit 2; }

cmdline="console=nfcon debug=nfcon root=/dev/acsi0p2 rw rdinit=/none init=/init"
[ -z "$initargs" ] || cmdline="$cmdline -- $initargs"
echo "== Hatari ($machine, $clock MHz${opts:+, $opts}): $bytes bytes each way${crtscts:+, RTS/CTS}"
HATARI_OPTS="--rs232-in $pty --rs232-out $pty" \
  "$here/tools/hatari-ttp-boot.sh" -I "$dir/disk.img" -R -e "stlx sertest: done" -n 60000 \
    -l "$dir/run.log" -m "$machine" -c "$clock" -r "$ram" ${opts:+-o "$opts"} -- $cmdline > /dev/null
boot=$?
# the host side times out on its own if the ST never got that far
wait "$xfer"
xs=$?

grep "^stlx sertest:\|atarist-mfp-serial" "$dir/run.log"
cat "$dir/xfer.log"
if [ $boot -ne 0 ]; then
  echo "the boot or sertest failed (hatari-ttp-boot.sh exit $boot); see $dir/run.log" >&2
  exit 3
fi
sent=$(sed -n 's/^serial-xfer: ST is ready.*crc32 \([0-9a-f]*\)$/\1/p' "$dir/xfer.log")
got=$(sed -n "s/^stlx sertest: received $bytes of $bytes bytes, crc32 \([0-9a-f]*\),.*/\1/p" "$dir/run.log")
if [ -z "$sent" ] || [ "$sent" != "$got" ]; then
  echo "== host->ST: FAILED (host sent crc32 ${sent:-?}, the ST received ${got:-a short count})" >&2
  exit 1
fi
echo "== host->ST: $bytes bytes, crc32 $sent on both ends"
if [ $xs -ne 0 ]; then
  echo "== ST->host: FAILED (serial-xfer.py exit $xs)" >&2
  exit 1
fi
echo "== ST->host: $bytes bytes, crc32 $(sed -n 's/^serial-xfer: received.*expected crc32 \([0-9a-f]*\): match$/\1/p' "$dir/xfer.log") on both ends"
echo "== passed"
