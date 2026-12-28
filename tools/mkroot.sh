#!/bin/bash
# Stage the BusyBox root for the Atari ST, in one of its shapes, from
# build/busybox (tools/busybox-build.sh) and build/userland (tools/userbuild.sh).
#
# Usage: tools/mkroot.sh -x|-e|-t|-i DIR
#   -x    the initramfs ("XIP") root: DIR/INITRD.CPI, a cpio the loader hands
#         the kernel as initrd=, holding BusyBox, its links, BusyBox init with
#         DIR/inittab, the device nodes and /etc; and DIR/root/, the content
#         of the ACSI ext2 partition that the inittab mounts on /root. The
#         kernel maps a flat binary's text in place from the initramfs
#         (ramfs; init/initramfs.c truncates each file to its size so the
#         pages are contiguous), so every process shares BusyBox's text.
#         The measured alternative (the BusyBox item); not installed.
#   -e    the ext2 root: DIR/root/, the content of the ACSI partition with
#         BusyBox, its links, /init = stlxinit (userland/stlxinit.c), which
#         /sbin/init also points at, and /etc,
#         plus DIR/nodes for tools/mkacsi-image.sh -n (device nodes are made
#         by debugfs, no root privileges needed). Here the kernel copies the
#         text per process (mm/nommu.c do_mmap_private), which is what the
#         BusyBox item measured against the other shape. This is the root
#         the installer item chose: 5 s faster to boot at 16 MHz than reading
#         the initrd through TOS, and the root is the partition, as the
#         initiative says.
#   -t    the ext2 root as -e stages it, plus DIR/ROOT.TGZ: the same content
#         with the device nodes, as a gzip'd ustar tarball written by
#         Python's tarfile (device nodes without root privileges), owner
#         0:0 throughout, which the installer unpacks onto the partition
#         with "gunzip -c | tar -x" (userland/install.sh).
#   -i    the install initramfs: DIR/INSTALL.CPI with the installer's BusyBox
#         (build/busybox-install, tools/busybox-build.sh -f
#         userland/busybox-install.frag), acsipart (userland/acsipart.c),
#         userland/install.sh as /init, the device nodes for two ACSI
#         targets with all 15 partitions each, and the mount points. The
#         loader hands it over as initrd=INSTALL.CPI, no root=.
# The ext2 root also has the SSH client (project/reference/ssh.md), and never
# a random seed: a seed in an image would be the same on every machine.
# Every shape carries the same /etc/profile; the ext2 root also /etc/passwd
# and /etc/group (root without a password, for login on ttyS0). Device
# nodes: console (5,1), tty0 (4,0), tty1-3, ttyS0 (4,64, the modem port),
# null (1,3), zero (1,5), random (1,8), urandom (1,9), tty (5,0, where ssh
# asks its questions), acsi0 (28,0) and its partitions acsi0p1..acsi0p8
# (28,1..8: major 28, the old ACSI major, as drivers/block/atari_acsi.c
# registers it; minor = target * 16 + partition).
#
# The cpio is written by the kernel build's usr/gen_init_cpio from a list, the
# way the built-in initramfs is (initramfs/initramfs.list.in).
# See project/workflow/completed/20261204_busybox_userland.md and the
# installer item.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mode=
while getopts "xetih" opt; do
  case $opt in
    x) mode=xip ;; e) mode=ext2 ;; t) mode=tar ;; i) mode=install ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
shift $((OPTIND - 1))
[ -n "$mode" ] && [ $# -eq 1 ] || { echo "usage: $0 -x|-e|-t|-i DIR" >&2; exit 2; }
dir=$1
bb=$here/build/busybox
[ "$mode" = install ] && bb=$here/build/busybox-install
gen=$here/build/kbuild-st/usr/gen_init_cpio
for f in "$bb/busybox" "$bb/busybox.links"; do
  [ -f "$f" ] || { echo "missing $f (tools/busybox-build.sh${mode:+ -f userland/busybox-install.frag -o build/busybox-install})" >&2; exit 2; }
done

mkdir -p "$dir"
dir=$(cd "$dir" && pwd)
rm -rf "$dir/root" "$dir/INITRD.CPI" "$dir/INSTALL.CPI" "$dir/ROOT.TGZ" "$dir/nodes" "$dir/inittab" "$dir/initrd.list" "$dir/install.list"

profile='export HOME=/root
export PATH=/bin:/sbin:/usr/bin
export PS1="stlx# "
shutdown() { case "$1" in -r) reboot ;; -h|-P|-p|"") poweroff ;; *) echo "usage: shutdown [-h|-r] [now]" ;; esac; }
'
# tty1..tty3: the virtual consoles (Alt+F1..F3); tty0 is whichever is shown
nodes='/dev/console c 5 1
/dev/tty0 c 4 0
/dev/tty1 c 4 1
/dev/tty2 c 4 2
/dev/tty3 c 4 3
/dev/ttyS0 c 4 64
/dev/null c 1 3
/dev/zero c 1 5
/dev/random c 1 8
/dev/urandom c 1 9
/dev/tty c 5 0
/dev/acsi0 b 28 0'
for p in 1 2 3 4 5 6 7 8; do nodes="$nodes
/dev/acsi0p$p b 28 $p"; done

node_lines() { # the nodes as gen_init_cpio lines
  echo "$1" | while read -r p t maj min; do echo "nod $p 600 0 0 $t $maj $min"; done
}
link_lines() { # BusyBox's links as gen_init_cpio lines
  while read -r p; do
    case "$p" in ""|/bin/busybox) continue ;; esac
    echo "slink $p /bin/busybox 777 0 0"
  done < "$bb/busybox.links"
}
stage_ext2() { # DIR/root and DIR/nodes
  local init=$here/build/userland/stlxinit r=$dir/root
  [ -f "$init" ] || { echo "missing $init (tools/userbuild.sh)" >&2; exit 2; }
  mkdir -p "$r/bin" "$r/sbin" "$r/usr/bin" "$r/etc" "$r/proc" "$r/root" "$r/tmp" "$r/dev"
  cp "$bb/busybox" "$r/bin/busybox" && chmod 755 "$r/bin/busybox"
  while read -r p; do
    case "$p" in ""|/bin/busybox) continue ;; esac
    ln -s /bin/busybox "$r$p"
  done < "$bb/busybox.links"
  cp "$init" "$r/init" && chmod 755 "$r/init"
  # the serial check's ST side, for the run on the machine (userland/sertest.c)
  if [ -f "$here/build/userland/sertest" ]; then
    cp "$here/build/userland/sertest" "$r/bin/sertest" && chmod 755 "$r/bin/sertest"
  fi
  # sl0 on the modem port in one command (userland/slipup.c), and the name
  # server slirp answers as on the other end (tools/slip-host.py)
  for p in slipup sliphold; do
    if [ -f "$here/build/userland/$p" ]; then
      cp "$here/build/userland/$p" "$r/bin/$p" && chmod 755 "$r/bin/$p"
    fi
  done
  # the SSH client: userland/ssh.c in front of Dropbear's programs. A release
  # (-t) must have it; the other tests' roots do without
  if [ -f "$here/build/dropbear/built" ] && [ -f "$here/build/userland/ssh" ]; then
    mkdir -p "$r/usr/libexec" "$r/usr/share/doc/dropbear"
    cp "$here/build/userland/ssh" "$r/bin/ssh" && chmod 755 "$r/bin/ssh"
    ln -s ssh "$r/bin/ssh-keygen"
    for p in dbclient dropbearkey; do
      cp "$here/build/dropbear/$p" "$r/usr/libexec/$p" && chmod 755 "$r/usr/libexec/$p"
    done
    cp "$here/build/dropbear/LICENSE" "$r/usr/share/doc/dropbear/LICENSE"
  elif [ "$mode" = tar ]; then
    echo "missing build/dropbear or build/userland/ssh (tools/dropbear-build.sh, tools/userbuild.sh)" >&2; exit 2
  fi
  echo 'nameserver 10.0.2.3' > "$r/etc/resolv.conf"
  # /sbin/init is the kernel's first choice when the command line names no
  # init=: point it at stlxinit, not at BusyBox, whose init without an
  # inittab respawns shells on tty2-4 that this root has no nodes for, a
  # storm of "exited. Scheduling for restart" over the screen
  ln -sf /init "$r/sbin/init"
  printf '%s' "$profile" > "$r/etc/profile"
  # for login on the serial line (getty=ttyS0): root, no password
  echo 'root::0:0:root:/root:/bin/sh' > "$r/etc/passwd"
  echo 'root:x:0:' > "$r/etc/group"
  echo "$nodes" > "$dir/nodes"
  printf 'root: %d KB, %d links, nodes in %s\n' "$(du -sk "$r" | cut -f1)" "$(grep -c . "$bb/busybox.links")" "$dir/nodes"
}

case $mode in
xip)
  [ -x "$gen" ] || { echo "missing $gen (tools/kbuild.sh)" >&2; exit 2; }
  # the inittab: /proc first (hush re-executes itself through /proc/self/exe),
  # then kernel messages below KERN_ERR kept off the screen (a printk drawn
  # on the console while a key arrives loses an ACIA byte, see the item; the
  # first one is "random: crng init done", fed by the first keystrokes),
  # the ACSI partition on /root, the time since boot on /dev/console (the
  # NatFeats log in Hatari) for the boot-to-prompt number, then the shell on
  # the screen as a login shell (reads /etc/profile), started again when it
  # exits; the same on tty2 and tty3 (Alt+F2, Alt+F3), started at once here
  # since the text is shared (the ext2 root's stlxinit starts them when the
  # console is first switched to them). poweroff/reboot/halt signal init,
  # which runs the shutdown lines.
  cat > "$dir/inittab" <<'TAB'
::sysinit:/bin/mount -t proc proc /proc
::sysinit:/bin/dmesg -n 4
::sysinit:/bin/mount -t ext2 -o rw /dev/acsi0p2 /root
::sysinit:/bin/echo stlx init: uptime at init
::sysinit:/bin/cat /proc/uptime
::sysinit:/bin/echo stlx init: shell on /dev/tty1
tty1::respawn:-/bin/sh
tty2::respawn:-/bin/sh
tty3::respawn:-/bin/sh
::shutdown:/bin/sync
::shutdown:/bin/umount /root
TAB
  printf '%s' "$profile" > "$dir/profile"
  {
    echo "dir /dev 755 0 0"
    node_lines "$nodes"
    for d in /bin /sbin /usr /usr/bin /etc /proc /root /tmp; do echo "dir $d 755 0 0"; done
    echo "file /bin/busybox $bb/busybox 755 0 0"
    link_lines
    echo "slink /init /bin/busybox 777 0 0"
    echo "file /etc/inittab $dir/inittab 644 0 0"
    echo "file /etc/profile $dir/profile 644 0 0"
  } > "$dir/initrd.list"
  "$gen" "$dir/initrd.list" > "$dir/INITRD.CPI"
  # the partition: only what persists; /root is its mount point in the ramfs
  mkdir -p "$dir/root/lost+found"
  printf 'the ACSI partition, mounted on /root by the inittab\n' > "$dir/root/README"
  printf 'INITRD.CPI: %d bytes (%d entries)\n' "$(stat -c %s "$dir/INITRD.CPI")" "$(grep -c . "$dir/initrd.list")"
  ;;
ext2)
  stage_ext2
  ;;
tar)
  stage_ext2
  # ustar, not pax: BusyBox tar reads ustar and GNU headers; every entry
  # owned by root; the device nodes from the list, which the staged tree
  # cannot hold without privileges; mtime 0 keeps the tarball reproducible
  python3 -I - "$dir/root" "$dir/nodes" "$dir/ROOT.TGZ" <<'PY'
import gzip, os, sys, tarfile
root, nodes, out = sys.argv[1:]
def owner(ti):
    ti.uid = ti.gid = 0
    ti.uname = ti.gname = "root"
    ti.mtime = 0
    ti.mode &= ~0o022          # not group/world writable, whatever the host's umask
    return ti
# gzip's header carries a timestamp; 0 keeps two builds of the same root identical
with gzip.GzipFile(out, "wb", compresslevel=9, mtime=0) as gz, \
     tarfile.open(fileobj=gz, mode="w", format=tarfile.USTAR_FORMAT) as tar:
    tar.add(root, arcname=".", recursive=True, filter=owner)
    for line in open(nodes):
        parts = line.split()
        if len(parts) != 4:
            continue
        path, kind, maj, mn = parts
        ti = tarfile.TarInfo("." + path)
        ti.type = tarfile.CHRTYPE if kind == "c" else tarfile.BLKTYPE
        ti.mode = 0o600
        ti.devmajor, ti.devminor = int(maj), int(mn)
        tar.addfile(owner(ti))
n = len(tarfile.open(out).getmembers())
print("ROOT.TGZ: %d bytes (%d entries)" % (os.path.getsize(out), n))
PY
  ;;
install)
  [ -x "$gen" ] || { echo "missing $gen (tools/kbuild.sh)" >&2; exit 2; }
  acsipart=$here/build/userland/acsipart
  [ -f "$acsipart" ] || { echo "missing $acsipart (tools/userbuild.sh)" >&2; exit 2; }
  # two ACSI targets, every partition slot the kernel can create (16 minors
  # a target); the installer names the one it is told
  inodes='/dev/console c 5 1
/dev/tty0 c 4 0
/dev/null c 1 3
/dev/zero c 1 5'
  for t in 0 1; do
    inodes="$inodes
/dev/acsi$t b 28 $((t * 16))"
    for p in $(seq 1 15); do inodes="$inodes
/dev/acsi${t}p$p b 28 $((t * 16 + p))"; done
  done
  printf '%s' "$profile" > "$dir/profile"
  {
    echo "dir /dev 755 0 0"
    node_lines "$inodes"
    for d in /bin /sbin /usr /usr/bin /etc /proc /tmp /mnt /mnt/tos /mnt/target; do echo "dir $d 755 0 0"; done
    echo "file /bin/busybox $bb/busybox 755 0 0"
    link_lines
    echo "file /bin/acsipart $acsipart 755 0 0"
    echo "file /init $here/userland/install.sh 755 0 0"
    echo "file /etc/profile $dir/profile 644 0 0"
  } > "$dir/install.list"
  "$gen" "$dir/install.list" > "$dir/INSTALL.CPI"
  printf 'INSTALL.CPI: %d bytes (%d entries)\n' "$(stat -c %s "$dir/INSTALL.CPI")" "$(grep -c . "$dir/install.list")"
  ;;
esac
