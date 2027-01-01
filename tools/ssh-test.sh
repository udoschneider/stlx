#!/bin/bash
# Test the SSH client in headless Hatari against this machine's OpenSSH server.
#
# Usage: tools/ssh-test.sh [-d DIR] [-m MACHINE] [-c CLOCK] [-o OPTS] [-q]
#   -d DIR   work directory (default build/ssh-test)
#   -m, -c, -o   the machine for the login run (default megaste, 16,
#            "cpu=16 cache=on"; for a plain ST: -m st -c 8 -o "")
#   -q       the login run only, without curvetest
#
# Two boots side by side from ext2 roots:
#   login   everything is typed on the ST keyboard. slipup; ssh-keygen, which
#           asks for keys to make the random seed; the public key goes to the
#           PC with nc. Then ssh, answering its host key question: a session
#           with a terminal in which a line is typed and comes back and 4 KB
#           arrive intact; a second ssh, which must ask for nothing and get
#           the remote command's exit status; and an ssh to a server that
#           shows another host key (known hosts go by name, not port), which
#           must be refused.
#   curve   curvetest on an 8 MHz ST: the assembly arithmetic against the
#           original's, and the RFC test vectors (tools/dropbear-build.sh).
#
# The servers are sshd processes of this user on 127.0.0.1, with throw-away
# keys, which accept only the key made in the test and run only a fixed
# script. They end with the test. Needs openssh-server installed.
#
# Hatari runs faster than real time, so a server's LoginGraceTime (120 s in
# OpenSSH) is not tested: compare the login time printed at the end with it.
#
# Exit status: 0 passed; 1 a check failed; 2 setup; 3 a boot failed.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
dir=$bld/ssh-test machine=megaste clock=16 opts="cpu=16 cache=on" quick=
while getopts "d:m:c:o:qh" opt; do
  case $opt in
    d) dir=$OPTARG ;; m) machine=$OPTARG ;; c) clock=$OPTARG ;; o) opts=$OPTARG ;; q) quick=1 ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
kernel=${KERNEL:-$bld/kbuild-net/vmlinux.bin}
ttp=$bld/loader/LINUX.TTP
sshd=$(PATH=$PATH:/usr/sbin command -v sshd) || { echo "no sshd (apt install openssh-server)" >&2; exit 2; }
for f in "$kernel" "$ttp" "$bld/userland/ssh" "$bld/dropbear/built"; do
  [ -f "$f" ] || { echo "missing $f (tools/build-all.sh)" >&2; exit 2; }
done
mkdir -p "$dir" && dir=$(cd "$dir" && pwd) || exit 2
pids=()
trap '[ ${#pids[@]} -eq 0 ] || kill "${pids[@]}" 2>/dev/null' EXIT

rm -rf "$dir/ssh" "$dir/boot" && mkdir -p "$dir/boot" && mkdir -m 700 "$dir/ssh" || exit 2
cp "$ttp" "$dir/boot/LINUX.TTP" && cp "$kernel" "$dir/boot/VMLINUX.BIN" || exit 2
printf '#Z 01 C:\\LINUX.TTP@\r\n' > "$dir/boot/EMUDESK.INF"
"$here/tools/mkroot.sh" -e "$dir" > "$dir/stage.txt" || exit 2
[ ! -e "$dir/root/etc/random-seed" ] || { echo "the root ships a random seed" >&2; exit 1; }
install -m 755 "$bld/dropbear/curvetest" "$dir/root/bin/curvetest" || exit 2
"$here/tools/mkacsi-image.sh" -n "$dir/nodes" "$dir/login.img" "$dir/boot" "$dir/root" > /dev/null &&
  cp "$dir/login.img" "$dir/curve.img" || exit 2

# ---- the servers: two host keys, one session script
ports=($(python3 -I -c '
import socket
s = [socket.create_server(("127.0.0.1", 0)) for _ in range(3)]
print(*[x.getsockname()[1] for x in s])')) || exit 2
seq -w 1 1000000 | head -c 4096 > "$dir/ssh/text"
cat > "$dir/ssh/session.sh" <<SH
#!/bin/sh
if [ -n "\$SSH_ORIGINAL_COMMAND" ]; then echo "asked: \$SSH_ORIGINAL_COMMAND"; exit 7; fi
echo "session on \$(tty)"
read line
cat "$dir/ssh/text"
echo; echo "you typed <\$line>"
SH
chmod 755 "$dir/ssh/session.sh"
: > "$dir/ssh/authorized" && chmod 600 "$dir/ssh/authorized"
for i in 1 2; do
  ssh-keygen -q -t ed25519 -N '' -f "$dir/ssh/host$i" || exit 2
  cat > "$dir/ssh/config$i" <<CFG
ListenAddress 127.0.0.1
Port ${ports[$((i - 1))]}
HostKey $dir/ssh/host$i
AuthorizedKeysFile $dir/ssh/authorized
PidFile none
UsePAM no
StrictModes no
PasswordAuthentication no
KbdInteractiveAuthentication no
DisableForwarding yes
ForceCommand $dir/ssh/session.sh
LogLevel VERBOSE
CFG
  "$sshd" -D -e -f "$dir/ssh/config$i" > "$dir/ssh/sshd$i.log" 2>&1 &
  pids+=($!)
done
# takes the public key off the ST
python3 -I - "${ports[2]}" "$dir/ssh/authorized" <<'PY' &
import socket, sys
s = socket.create_server(("127.0.0.1", int(sys.argv[1])))
s.settimeout(200)
c, _ = s.accept()
c.settimeout(60)
line = c.makefile("rb").readline()
open(sys.argv[2], "wb").write(line)
c.sendall(b"key-stored\n")
PY
pids+=($!)
rm -f "$dir/login.pty"
python3 -I "$here/tools/slip-host.py" -v --pty "$dir/login.pty" > "$dir/host.log" 2>&1 &
pids+=($!)
for _ in $(seq 50); do [ -L "$dir/login.pty" ] && break; sleep 0.1; done
[ -L "$dir/login.pty" ] || { echo "slip-host.py did not start" >&2; cat "$dir/host.log" >&2; exit 2; }

# ---- the two scenarios
user=$(id -un) p1=${ports[0]} p2=${ports[1]} p3=${ports[2]}
keys="the quick brown fox jumps over the lazy dog, then it rests a while and goes on"
cat > "$dir/login.drive" <<DRV
wait-log stlx init: shell on
wait-screen / #
type slipup
wait-screen gateway 10.0.2.2
type ssh-keygen; echo rc-\$?-gen
wait-screen Type any keys
type $keys
wait-screen rc-0-gen
shot keygen
type /usr/libexec/dropbearkey -y -f /root/.ssh/id_dropbear | grep ^ssh | nc 10.0.2.2 $p3
wait-screen key-stored
type cat /proc/uptime; ssh -p $p1 $user@10.0.2.2; echo rc-\$?-one; cat /proc/uptime
wait-screen (y/n)
shot question
type y
wait-screen session on
shot session
type Hello from the ST
wait-screen rc-0-one
shot one
type cat /proc/uptime; ssh -p $p1 $user@10.0.2.2 some words; echo rc-\$?-two; cat /proc/uptime; free; echo rc-"mem"
wait-screen rc-mem
shot two
type ssh -p $p2 $user@10.0.2.2 x; echo rc-\$?-three
wait-screen rc-1-three
shot three
type ls -l /etc/random-seed /root/.ssh; ps | grep ssh; echo ls-"done"
wait-screen ls-done
shot files
type poweroff
DRV
cat > "$dir/curve.drive" <<'DRV'
wait-log stlx init: shell on
wait-screen / #
type curvetest 100
wait-screen curvetest: p
shot curve
type poweroff
DRV
boot() { # name, frame budget, then hatari-ttp-boot options
  local name=$1 n=$2; shift 2
  rm -rf "$dir/shots-$name" && mkdir -p "$dir/shots-$name"
  STLX_DRIVE_WAIT=90 STLX_DRIVE=$dir/$name.drive "$here/tools/hatari-ttp-boot.sh" -I "$dir/$name.img" -K "$here/tools/shell-drive.py" \
    -s "$dir/shots-$name/last.png" -n "$n" -l "$dir/$name.log" "$@" -- \
    console=tty0 console=nfcon debug=nfcon root=/dev/acsi0p2 rw rdinit=/none init=/init > "$dir/$name.out" 2>&1
}
text() { python3 -I "$here/tools/screen-text.py" "$dir/shots-$1/$2.png" 2>/dev/null | grep -v '^screen-text' | sed 's/^ *[0-9]*|//'; }
echo "== Hatari ($machine, $clock MHz${opts:+, $opts}): ssh to this machine's sshd${quick:+, without curvetest}"
HATARI_OPTS="--rs232-in $dir/login.pty --rs232-out $dir/login.pty" \
  boot login 80000 -m "$machine" -c "$clock" ${opts:+-o "$opts"} &
l=$! crc=0
if [ -z "$quick" ]; then boot curve 40000 -m st -c 8 & c=$!; wait "$c"; crc=$?; fi
wait "$l"; lrc=$?
# the boot script doesn't report a scenario that stopped half way
grep -q 'shell-drive: typed "poweroff"' "$dir/login.log" || lrc=stopped
[ -n "$quick" ] || grep -q 'shell-drive: typed "poweroff"' "$dir/curve.log" || crc=stopped
if [ "$lrc" != 0 ] || [ "$crc" != 0 ]; then
  echo "== a boot failed (login $lrc, curve $crc); see $dir/*.log" >&2
  grep -h "shell-drive: timeout\|shell-drive: no \|Kernel panic" "$dir"/login.log "$dir"/curve.log >&2
  exit 3
fi

# ---- the results
bad=0
check() { # what, then a command that must succeed
  local what=$1; shift
  if "$@"; then echo "== $what: ok"; else echo "== $what: FAILED" >&2; bad=1; fi
}
on() { text "$1" "$2" | grep -qF -- "$3"; }
not() { ! "$@"; }
check "ssh-keygen, with a seed from typed keys" on login keygen "ssh-ed25519 "
check "the host key question" on login question "(y/n)"
check "a session with a terminal" on login session "session on /dev/pts/"
check "a typed line goes there and back" on login one "you typed <Hello from the ST>"
tail -n 15 "$dir/ssh/text" > "$dir/ssh/want"
text login one | tr -d ' ' > "$dir/ssh/got"
check "the end of 4 KB of output" sh -c "grep -vxFf '$dir/ssh/got' '$dir/ssh/want' | wc -l | grep -qx \"\$1\"" _ 0
check "the remote command and its exit status" on login two "rc-7-two"
check "the second ssh asks for nothing" not on login two "Type any keys"
check "another host key is refused" on login three "ost key mismatch"
check "the refused one runs nothing" not on login three "asked: x"
check "a new seed for next time" on login files "/etc/random-seed"
check "one ssh-hold, however many ssh" sh -c 'grep -c "ssh-hold" "$1" | grep -qx 1' _ <(text login files)
check "no memory trouble" not grep -aqE "nommu: Alloc|Out of memory|panic|allocation failure" "$dir/login.log"
if [ -z "$quick" ]; then
  check "curvetest at 8 MHz" on curve curve "curvetest: passed"
  text curve curve | grep ' ms'
fi
text login two | awk '/^[0-9.]+ [0-9.]+ *$/{p=t; t=$1} /^Mem:/{m=$NF} END{printf "== ssh, one command, exit: %.0f s; MemAvailable %d KB\n", t-p, m}'
[ $bad -eq 0 ] || exit 1
echo "== passed"
