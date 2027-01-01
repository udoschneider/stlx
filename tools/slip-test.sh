#!/bin/bash
# The networking check in Hatari: the modem port on a pty with user-mode NAT
# (tools/slip-host.py) on the other end, sl0 brought up with CSLIP by one
# command. No root, no internet access.
#
# Usage: tools/slip-test.sh [options]
#   -d DIR    work directory (default build/slip-test)
#   -m MACH   Hatari machine (default megaste), -c CLOCK (16), -r RAM MB (4)
#   -o OPTS   loader options (default "cpu=16 cache=on")
#   -k FILE   kernel (default build/kbuild-net/vmlinux.bin)
#   -f KB     the floor for MemAvailable (default 700)
#   -N HOST   also resolve HOST through slirp's name server and ask its port 80
#             for a page: needs internet access, so it is off by default
#
# Two boots side by side from the installed root's shape (tools/mkroot.sh -e):
#   net   BusyBox's shell runs a script as init: "slipup", "ping -c 20" to the
#         gateway 10.0.2.2, then a line through "nc" to a listener on this
#         machine's 127.0.0.1, which must arrive, and whose answer must come
#         back, then 16 KB of random bytes to the ST and back again
#   mem   userland/rootinit.c with slipup=1: MemAvailable with sl0 up
# Before them tools/slip-vj-test.py checks the host's header compression.
#
# Hatari paces nothing and loses nothing, so 0 % loss here says that the
# protocol works; loss on a real line is the Mega STE run's.
#
# Exit status: 0 passed; 1 ping lost packets or a line did not arrive;
# 2 setup error; 3 a boot failed; 4 MemAvailable under the floor; 5 the
# TCP connections did not use compressed headers in both directions; 6 the
# 16 KB differ or are short; 7 (-N) no answer from HOST.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
dir=$bld/slip-test machine=megaste clock=16 ram=4 opts="cpu=16 cache=on" floor=700 name=
kernel=$bld/kbuild-net/vmlinux.bin
while getopts "d:m:c:r:o:k:f:N:h" opt; do
  case $opt in
    d) dir=$OPTARG ;; m) machine=$OPTARG ;; c) clock=$OPTARG ;; r) ram=$OPTARG ;;
    o) opts=$OPTARG ;; k) kernel=$OPTARG ;; f) floor=$OPTARG ;; N) name=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
ttp=$bld/loader/LINUX.TTP
for f in "$kernel" "$ttp" "$bld/userland/slipup" "$bld/userland/sliphold" "$bld/userland/rootinit"; do
  [ -f "$f" ] || { echo "missing $f (tools/kbuild.sh, tools/ttpbuild.sh, tools/userbuild.sh)" >&2; exit 2; }
done
mkdir -p "$dir" && dir=$(cd "$dir" && pwd) || exit 2
python3 -I "$here/tools/slip-vj-test.py" || exit 2

pids=()
trap '[ ${#pids[@]} -eq 0 ] || kill "${pids[@]}" 2>/dev/null' EXIT

rm -rf "$dir/boot" && mkdir -p "$dir/boot" || exit 2
cp "$ttp" "$dir/boot/LINUX.TTP" && cp "$kernel" "$dir/boot/VMLINUX.BIN" || exit 2
printf '#Z 01 C:\\LINUX.TTP@\r\n' > "$dir/boot/EMUDESK.INF"
"$here/tools/mkroot.sh" -e "$dir" > "$dir/stage.txt" || exit 2
cp "$bld/userland/rootinit" "$dir/root/rootinit" && chmod 755 "$dir/root/rootinit" || exit 2

# the listener: takes one line, answers with one, keeps both in listen.log
rm -f "$dir/port" "$dir/listen.log"
python3 -I - "$dir/port" > "$dir/listen.log" 2>&1 <<'PY' &
import os, socket, sys
s = socket.create_server(("127.0.0.1", 0))
with open(sys.argv[1] + ".tmp", "w") as f:
    f.write(str(s.getsockname()[1]))
os.rename(sys.argv[1] + ".tmp", sys.argv[1])
s.settimeout(150)
c, _ = s.accept()
c.settimeout(120)
f = c.makefile("rwb")
print("got: " + f.readline().decode("latin-1").rstrip(), flush=True)
f.write(b"hello from the host\n")
f.flush()
c.shutdown(socket.SHUT_WR)
while f.readline():
    pass
# 16 KB to the ST on one connection, and back on the next
blob = os.urandom(16384)
c, _ = s.accept()
c.sendall(blob)
c.shutdown(socket.SHUT_WR)
while c.recv(4096):
    pass
c, _ = s.accept()
c.settimeout(60)
back = b""
while True:
    d = c.recv(4096)
    if not d:
        break
    back += d
print("16 KB there and back: " + ("match" if back == blob else "MISMATCH, %d bytes came back" % len(back)), flush=True)
PY
pids+=($!)
listener=$!
for _ in $(seq 50); do [ -s "$dir/port" ] && break; sleep 0.1; done
[ -s "$dir/port" ] || { echo "the listener did not start" >&2; cat "$dir/listen.log" >&2; exit 2; }
port=$(cat "$dir/port")

printf 'HEAD / HTTP/1.0\r\nHost: %s\r\n\r\n' "$name" > "$dir/root/request"
cat > "$dir/root/nettest.sh" <<SH
/bin/mount -t proc proc /proc
export PATH=/bin:/sbin:/usr/bin
slipup || echo "stlx nettest: slipup failed"
ifconfig sl0
ping -c 20 10.0.2.2
echo "hello from the ST" | nc 10.0.2.2 $port
echo "stlx nettest: nc ended with \$?"
nc 10.0.2.2 $port < /dev/null > /tmp/blob
nc 10.0.2.2 $port < /tmp/blob
${name:+nc $name 80 < /request | head -n 1}
free
sync
echo "stlx nettest: done"
poweroff -f
SH
"$here/tools/mkacsi-image.sh" -n "$dir/nodes" "$dir/net.img" "$dir/boot" "$dir/root" > /dev/null || exit 2
cp "$dir/net.img" "$dir/mem.img" || exit 2

boot() { # name, expected text, kernel words
  local name=$1 text=$2 pty=$dir/$1.pty host rc; shift 2
  rm -f "$pty"
  python3 -I "$here/tools/slip-host.py" -v --pty "$pty" > "$dir/$name.host.log" 2>&1 &
  host=$!
  for _ in $(seq 50); do [ -L "$pty" ] && break; sleep 0.1; done
  [ -L "$pty" ] || { echo "slip-host.py did not start" >&2; cat "$dir/$name.host.log" >&2; return 2; }
  HATARI_OPTS="--rs232-in $pty --rs232-out $pty" \
    "$here/tools/hatari-ttp-boot.sh" -I "$dir/$name.img" -R -e "$text" -n 12000 -l "$dir/$name.log" \
      -m "$machine" -c "$clock" -r "$ram" ${opts:+-o "$opts"} -- \
      console=nfcon root=/dev/acsi0p2 rw rdinit=/none "$@" > "$dir/$name.out" 2>&1
  rc=$?
  kill "$host"; wait "$host" 2>/dev/null
  return $rc
}
echo "== Hatari ($machine, $clock MHz${opts:+, $opts}): ping, nc and memory over CSLIP"
boot net "stlx nettest: done" init=/bin/sh -- /nettest.sh &
net=$!
boot mem "stlx rootinit: done" init=/rootinit slipup=1 &
mem=$!
wait "$net"; nrc=$?
wait "$mem"; mrc=$?
kill "$listener" 2>/dev/null; wait "$listener" 2>/dev/null

grep -aE '^stlx (slipup|nettest)|packets transmitted|round-trip|^hello from' "$dir/net.log"
cat "$dir/listen.log"
tail -n 1 "$dir/net.host.log"
grep -aE '^stlx rootinit: (slipup|Mem|Slab)' "$dir/mem.log"
[ $nrc -eq 0 ] && [ $mrc -eq 0 ] || { echo "== a boot failed (net $nrc, mem $mrc); see $dir/net.log, $dir/mem.log" >&2; exit 3; }
grep -aq "20 packets transmitted, 20 packets received, 0% packet loss" "$dir/net.log" || { echo "== ping: FAILED" >&2; exit 1; }
echo "== ping: 20 of 20"
grep -qx "got: hello from the ST" "$dir/listen.log" || { echo "== nc ST->host: FAILED" >&2; exit 1; }
grep -aq "^hello from the host" "$dir/net.log" || { echo "== nc host->ST: FAILED" >&2; exit 1; }
echo "== nc: a line in each direction"
tail -n 1 "$dir/net.host.log" | grep -qE ', [1-9][0-9]* with compressed.*, [1-9][0-9]* compressed' ||
  { echo "== CSLIP: FAILED, no compressed headers in one direction" >&2; exit 5; }
grep -qx "16 KB there and back: match" "$dir/listen.log" || { echo "== 16 KB there and back: FAILED" >&2; exit 6; }
echo "== nc: 16 KB there and back, identical"
if [ -n "$name" ]; then
  grep -a "^HTTP/" "$dir/net.log" || { echo "== $name by name: FAILED" >&2; exit 7; }
  echo "== $name: resolved and answered"
fi
avail=$(sed -n 's/^stlx rootinit: MemAvailable: *\([0-9]*\) kB.*/\1/p' "$dir/mem.log")
grep -aq "^stlx rootinit: slipup exit status 0" "$dir/mem.log" || { echo "== memory: sl0 was not up" >&2; exit 3; }
[ "${avail:-0}" -ge "$floor" ] || { echo "== memory: FAILED, MemAvailable ${avail:-?} KB, floor $floor KB" >&2; exit 4; }
echo "== memory: MemAvailable $avail KB with sl0 up, floor $floor KB"
echo "== passed"
