#!/bin/bash
# The shell check: BusyBox's hush on the ST console from an ACSI image, in
# headless Hatari, with commands typed on the ST keyboard and their output
# read off screenshots; plus the numbers the BusyBox item asks for.
#
# Usage: tools/shell-test.sh [options]
#   -d DIR    work directory (default build/shell-test): one subdirectory per
#             root variant with its image, logs, screenshots and results.txt
#   -v VAR    root variant: xip, ext2 or both (default both; ext2 only when
#             build/busybox/report.txt says its paper check passed)
#   -k FILE   kernel (default build/kbuild-st/vmlinux.bin, the one without
#             networking; build/kbuild-net/vmlinux.bin is the other)
#   -o OPTS   loader options for the Mega STE runs (default "cpu=16 cache=on")
#   -q        quick: the 16 MHz run of each variant only (no reboot, no 8 MHz)
#
# Variants (tools/mkroot.sh): "xip", BusyBox in an initramfs the loader passes
# as INITRD.CPI, its text mapped in place and shared, the ACSI partition
# mounted on /root; "ext2", BusyBox on the ACSI partition, its text loaded
# once and shared, with userland/stlxinit.c as init.
#
# Runs per variant (each a tools/hatari-ttp-boot.sh run driven by
# tools/shell-drive.py over the control socket):
#   A. Mega STE 16 MHz: wait for the prompt, then the command sequence
#      ls -l /, cat /proc/meminfo, dmesg | head, free, free, twice in a row,
#      then cat /proc/buddyinfo, Mem and Shared from /proc/$$/status and
#      /proc/1/status (on no-MMU, file-backed text is "Shared" whether
#      mapped in place or copied; "Mem" is the private data block and heap),
#      the shell's /proc/$$/maps, a marker file written to /root, the two
#      exec timings, vi opened on /etc/profile and quit (the largest applet,
#      for the stack size), then mkdir/touch/ls, "type shutdown", one shot
#      of top, Alt+F2 with the shell's fd 0 shown on the second terminal, Alt+F1 back, and
#      Tab completion of a path and of commands, cursor keys and history,
#      exit and a command in the shell that init starts next, poweroff. One screenshot per command.
#   B. The same image booted again: cat /root/marker must show the marker.
#   C. Stock ST 8 MHz (-m st -c 8): the prompt, then cat /proc/uptime around
#      an echo (one exec: the second cat) and around ls -l / (ls plus one
#      exec), and free. Run A ends with the same two timings at 16 MHz.
# The decoded screenshots give: MemFree / MemAvailable after the sequence
# (free), the largest free block (buddyinfo), the shell's and init's mapped
# memory (Mem: in status), uptime at the prompt and the seconds around ls at
# 8 MHz; the log gives uptime at init. All into DIR/VAR/results.txt.
#
# Exit status: 0 all passed; 1 run A did not reach its end (boot, prompt or a
# step timed out: the log says which); 2 setup; 3 run A's screenshots lack the
# ls output or the free output; 4 an exec failure was seen (ENOMEM, "can't",
# "Cannot allocate", "re-execute" on a screenshot, "Unable to" from the flat
# loader in the log); 5 the marker is missing after the reboot; 6 run C
# failed; 7 the virtual terminals did not switch; 8 Tab
# completion, cursor keys or history failed. With -v both, the first failing variant's code is returned after
# both ran; results.txt is written for whatever ran.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
dir=$bld/shell-test
variants="xip ext2"
opts="cpu=16 cache=on"
kernel=$bld/kbuild-st/vmlinux.bin
quick=
while getopts "d:v:o:k:qh" opt; do
  case $opt in
    d) dir=$OPTARG ;; o) opts=$OPTARG ;; q) quick=1 ;; k) kernel=$OPTARG ;;
    v) case $OPTARG in both) variants="xip ext2" ;; xip|ext2) variants=$OPTARG ;; *) echo "bad variant $OPTARG" >&2; exit 2 ;; esac ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done

ttp=$bld/loader/LINUX.TTP
bb=$bld/busybox
for f in "$kernel" "$ttp" "$bb/busybox" "$bb/busybox.links" "$bb/report.txt" "$bld/userland/stlxinit"; do
  [ -f "$f" ] || { echo "missing $f (tools/kbuild.sh, tools/ttpbuild.sh, tools/busybox-build.sh, tools/userbuild.sh)" >&2; exit 2; }
done
if [[ " $variants " == *" ext2 "* ]] && ! grep -q "ext2 paper check:.*: pass" "$bb/report.txt"; then
  echo "ext2 variant skipped: $(grep 'ext2 paper check' "$bb/report.txt")"
  variants=${variants/ext2/}
fi
boot=$here/tools/hatari-ttp-boot.sh
drive=$here/tools/shell-drive.py
text=$here/tools/screen-text.py
console="console=tty0 console=nfcon debug=nfcon"

decode() { python3 -I "$text" "$1" 2>/dev/null | grep -v '^screen-text' | sed 's/^[0-9]*|//'; }
has() { python3 -I "$text" -q -e "$2" "$1" >/dev/null 2>&1; }

# the scenarios
seq_steps() { # first ok number -> the five commands of the sequence
  local n=$1
  printf 'type ls -l /; echo ok-"%d"\nwait-screen ok-%d\nshot %s%02d\n' $n $n "$2" $n
  printf 'type cat /proc/meminfo; echo ok-"%d"\nwait-screen ok-%d\nshot %s%02d\n' $((n+1)) $((n+1)) "$2" $((n+1))
  printf 'type dmesg | head; echo ok-"%d"\nwait-screen ok-%d\nshot %s%02d\n' $((n+2)) $((n+2)) "$2" $((n+2))
  printf 'type free; echo ok-"%d"\nwait-screen ok-%d\nshot %s%02d\n' $((n+3)) $((n+3)) "$2" $((n+3))
  printf 'type free; echo ok-"%d"\nwait-screen ok-%d\nshot %s%02d\n' $((n+4)) $((n+4)) "$2" $((n+4))
}
scenario_a() {
  cat <<'EOF'
wait-log stlx init: shell on /dev/tty1
wait-screen / #
mark prompt
type cat /proc/uptime; echo ok-"0"
wait-screen ok-0
shot a00
EOF
  seq_steps 1 a
  seq_steps 6 a
  cat <<'EOF'
type cat /proc/buddyinfo; echo ok-"11"
wait-screen ok-11
shot a11
type grep -E "Mem|Shared" /proc/$$/status /proc/1/status; echo ok-"12"
wait-screen ok-12
shot a12
type cat /proc/$$/maps; echo ok-"13"
wait-screen ok-13
shot a13
type echo stlx marker written by the shell > /root/marker; sync; cat /root/marker; echo ok-"14"
wait-screen ok-14
shot a14
type cat /proc/uptime; echo hello; cat /proc/uptime; echo ok-"15"
wait-screen ok-15
shot a15
type cat /proc/uptime; ls -l /; cat /proc/uptime; echo ok-"16"
wait-screen ok-16
shot a16
type vi /etc/profile
wait-screen /etc/profile 1/
shot a17
type :q
type echo vi-"quit"
wait-screen vi-quit
shot a18
type mkdir /tmp/d; touch /tmp/d/f; ls /tmp/d; type shutdown; ps; echo ok-"19"
wait-screen ok-19
shot a19
type top -b -n 1 | head -n 3; uname -a; echo ok-"20"
wait-screen ok-20
shot a20
vt 2
wait-screen humble shell
type echo on-vt-"2"; ls -l /proc/$$/fd/0 | grep -o "tty[0-9]"; echo ok-"21"
wait-screen ok-21
shot a21
vt 1
type echo back-"1"; echo ok-"22"
wait-screen ok-22
shot a22
keys ls -d /et<Tab>prof<Tab>; echo tab-"path"<Enter>
wait-screen tab-path
keys dme<Tab>| hea<Tab>-n 1; echo tab-"command"<Enter>
wait-screen tab-command
keys echo arrow-helo<Left>l<Enter>
wait-screen arrow-hello
keys echo between<Enter>
sleep 1
keys <Up><Up><Backspace>p; echo hist-"ok"<Enter>
wait-screen arrow-hellp
wait-screen hist-ok
shot a23
type exit
sleep 4
type echo new-"shell"; echo ok-"24"
wait-screen ok-24
shot a24
type poweroff
EOF
}
scenario_b() {
  cat <<'EOF'
wait-log stlx init: shell on /dev/tty1
wait-screen / #
type cat /root/marker; echo ok-"0"
wait-screen ok-0
shot b00
type poweroff
EOF
}
scenario_c() {
  cat <<'EOF'
wait-log stlx init: shell on /dev/tty1
wait-screen / #
mark prompt
type cat /proc/uptime; echo ok-"0"
wait-screen ok-0
shot c00
type cat /proc/uptime; echo hello; cat /proc/uptime; echo ok-"1"
wait-screen ok-1
shot c01
type cat /proc/uptime; ls -l /; cat /proc/uptime; echo ok-"2"
wait-screen ok-2
shot c02
type free; echo ok-"3"
wait-screen ok-3
shot c03
type poweroff
EOF
}

run() { # variant dir, run name, scenario function, then hatari-ttp-boot options
  local d=$1 name=$2 scen=$3; shift 3
  $scen > "$d/$name.drive"
  STLX_DRIVE=$d/$name.drive "$boot" -I "$d/disk.img" -K "$drive" -s "$d/$name.png" -n 60000 \
    -l "$d/$name.log" "$@" > "$d/$name.out" 2>&1
  local st=$?
  grep -q "shell-drive: typed \"poweroff\"" "$d/$name.log" || { grep -h "shell-drive: timeout\|shell-drive: no \|Kernel panic\|Unable to" "$d/$name.log" | head -3 >&2; return 1; }
  return $st
}
# exec failures: on the screen (the shell's error messages) or in the log (the flat loader's)
exec_failed() { # variant dir
  local f
  for f in "$1"/a??.png "$1"/b00.png "$1"/c??.png; do
    [ -f "$f" ] || continue
    if decode "$f" | grep -q "can't\|Cannot allocate\|re-execute\|No such file\|not found"; then echo "$f: $(decode "$f" | grep -m1 "can't\|Cannot allocate\|re-execute\|No such file\|not found")"; return 0; fi
  done
  grep -h "Unable to mmap\|Unable to allocate\|Out of memory\|Kernel panic" "$1"/*.log 2>/dev/null | head -1 | grep . && return 0
  return 1
}
# the numbers, from the decoded screenshots and the log
uptime_at_init() { # log -> the seconds init reported (same line, or the next line for the inittab's cat)
  awk '{ sub(/\r$/, "") }
       /^stlx init: uptime at init [0-9]/ { print $NF; exit }
       /^stlx init: uptime at init$/ { want = 1; next }
       want && /^[0-9]+\.[0-9]+ / { print $1; exit }' "$1"
}
results() { # variant dir, variant name
  local d=$1 v=$2 r=$d/results.txt
  {
    echo "variant: $v"
    grep -h "^busybox:\|INITRD.CPI\|^root:" "$bb/report.txt" "$d/stage.txt" 2>/dev/null
    sed -n '2,3p' "$bb/report.txt"
    echo "uptime at init, 16 MHz (log, run A): $(uptime_at_init "$d/a.log") s"
    echo "uptime at the first command, 16 MHz (a00, includes the harness's polling): $(decode "$d/a00.png" | grep -m1 '^[0-9]*\.[0-9]* [0-9]' | cut -d' ' -f1) s"
    echo "free after the first sequence (a05): $(decode "$d/a05.png" | grep -m1 '^Mem:')"
    echo "free after the second sequence (a10): $(decode "$d/a10.png" | grep -m1 '^Mem:')"
    echo "buddyinfo after the sequences, free blocks of order 0..10 (a11): $(decode "$d/a11.png" | grep -m1 -A1 '^Node 0' | sed 's/^Node 0, zone *DMA//' | tr -s ' \n' ' ')"
    echo "status (a12): $(decode "$d/a12.png" | grep '^/proc' | tr -s ' ' | tr '\n' ';')"
    echo "maps of the shell (a13):"; decode "$d/a13.png" | grep -E '^[0-9a-f]{8}-' | sed 's/^/  /'
    echo "uptime around one exec (echo between two cats), 16 MHz (a15): $(decode "$d/a15.png" | grep '^[0-9]*\.[0-9]* [0-9]' | cut -d' ' -f1 | tr '\n' ' ')"
    echo "uptime around ls -l / plus one exec, 16 MHz (a16): $(decode "$d/a16.png" | grep '^[0-9]*\.[0-9]* [0-9]' | cut -d' ' -f1 | tr '\n' ' ')"
    if [ -f "$d/c00.png" ]; then
      echo "uptime at init, 8 MHz ST (log, run C): $(uptime_at_init "$d/c.log") s"
      echo "uptime at the first command, 8 MHz ST (c00, includes the harness's polling): $(decode "$d/c00.png" | grep -m1 '^[0-9]*\.[0-9]* [0-9]' | cut -d' ' -f1) s"
      echo "uptime around one exec, 8 MHz ST (c01): $(decode "$d/c01.png" | grep '^[0-9]*\.[0-9]* [0-9]' | cut -d' ' -f1 | tr '\n' ' ')"
      echo "uptime around ls -l / plus one exec, 8 MHz ST (c02): $(decode "$d/c02.png" | grep '^[0-9]*\.[0-9]* [0-9]' | cut -d' ' -f1 | tr '\n' ' ')"
      echo "free at 8 MHz (c03): $(decode "$d/c03.png" | grep -m1 '^Mem:')"
    fi
  } > "$r"
  cat "$r"
}

final=0
for v in $variants; do
  d=$dir/$v
  rm -rf "$d"; mkdir -p "$d/boot" || exit 2
  echo "== $v: staging the root and the image"
  if [ $v = xip ]; then "$here/tools/mkroot.sh" -x "$d" > "$d/stage.txt"; else "$here/tools/mkroot.sh" -e "$d" > "$d/stage.txt"; fi || exit 2
  cp "$ttp" "$d/boot/LINUX.TTP" && cp "$kernel" "$d/boot/VMLINUX.BIN" || exit 2
  printf '#Z 01 C:\\LINUX.TTP@\r\n' > "$d/boot/EMUDESK.INF"
  if [ $v = xip ]; then
    cp "$d/INITRD.CPI" "$d/boot/INITRD.CPI" || exit 2
    bootopts=(-i "$d/INITRD.CPI"); cmdline="$console"; imgopts=()
  else
    bootopts=(-R); cmdline="$console root=/dev/acsi0p2 rw rdinit=/none init=/init"; imgopts=(-n "$d/nodes")
  fi
  make_image() { "$here/tools/mkacsi-image.sh" "${imgopts[@]}" "$d/disk.img" "$d/boot" "$d/root" > /dev/null 2>&1; }
  make_image || exit 2
  code=0
  echo "== $v: run A, Mega STE $opts, the command sequence twice"
  if ! run "$d" a scenario_a "${bootopts[@]}" -o "$opts" -- $cmdline; then
    echo "$v: run A did not finish" >&2; code=1
  elif ! { has "$d/a01.png" "sbin" && has "$d/a01.png" "/ #" && has "$d/a04.png" "Mem:"; }; then
    echo "$v: run A's screenshots lack the ls or free output" >&2; code=3
  elif f=$(exec_failed "$d"); then
    echo "$v: exec failure: $f" >&2; code=4
  elif ! has "$d/a18.png" "vi-quit"; then
    echo "$v: vi did not open and quit" >&2; code=3
  elif ! { has "$d/a19.png" "shutdown is a function" && has "$d/a20.png" "Mem:" && has "$d/a20.png" "uClinux atarist"; }; then
    echo "$v: mkdir/touch/ls, shutdown, top or uname is not as expected (a19, a20)" >&2; code=3
  elif ! { has "$d/a23.png" "ls -d /etc/profile" && has "$d/a23.png" "dmesg | head -n 1" && has "$d/a23.png" "arrow-hello" && has "$d/a23.png" "arrow-hellp"; }; then
    echo "$v: FAILED: Tab completion, the arrow keys or history" >&2; code=8
  elif ! { has "$d/a21.png" "tty2" && has "$d/a22.png" "back-1"; }; then
    echo "$v: the second virtual terminal did not come up or the first did not come back (a21, a22)" >&2; code=7
  fi
  if [ $code -eq 0 ] && [ -z "$quick" ]; then
    echo "== $v: run B, the same image again: the marker"
    if ! run "$d" b scenario_b "${bootopts[@]}" -o "$opts" -- $cmdline || ! has "$d/b00.png" "stlx marker written by the shell"; then
      echo "$v: the marker is missing after the reboot" >&2; code=5
    fi
    echo "== $v: run C, stock ST 8 MHz"
    if [ $code -eq 0 ]; then
      make_image || exit 2   # a fresh image, so this run is a first boot too
      if ! run "$d" c scenario_c "${bootopts[@]}" -m st -c 8 -- $cmdline || ! has "$d/c02.png" "sbin"; then
        echo "$v: the 8 MHz run failed" >&2; code=6
      elif f=$(exec_failed "$d"); then
        echo "$v: exec failure: $f" >&2; code=4
      fi
    fi
  fi
  results "$d" "$v"
  [ $code -eq 0 ] && echo "== $v passed" || { echo "== $v failed with $code"; [ $final -eq 0 ] && final=$code; }
done
exit $final
