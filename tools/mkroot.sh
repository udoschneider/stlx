#!/bin/bash
# Stage the BusyBox root for the Atari ST, in one of its two shapes, from
# build/busybox (tools/busybox-build.sh) and build/userland (tools/userbuild.sh).
#
# Usage: tools/mkroot.sh -x|-e DIR
#   -x    the initramfs ("XIP") root: DIR/INITRD.CPI, a cpio the loader hands
#         the kernel as initrd=, holding BusyBox, its links, BusyBox init with
#         DIR/inittab, the device nodes and /etc; and DIR/root/, the content
#         of the ACSI ext2 partition that the inittab mounts on /root. The
#         kernel maps a flat binary's text in place from the initramfs
#         (ramfs; init/initramfs.c truncates each file to its size so the
#         pages are contiguous), so every process shares BusyBox's text.
#   -e    the ext2 root: DIR/root/, the content of the ACSI partition with
#         BusyBox, its links, /init = stlxinit (userland/stlxinit.c) and /etc,
#         plus DIR/nodes for tools/mkacsi-image.sh -n (device nodes are made
#         by debugfs, no root privileges needed). Here the kernel copies the
#         text per process (mm/nommu.c do_mmap_private), which is what the
#         BusyBox item measures against the other shape.
# Both carry the same BusyBox and the same /etc/profile. Device nodes:
# console (5,1), tty0 (4,0), null (1,3), zero (1,5), acsi0 (28,0) and its
# partitions acsi0p1, acsi0p2 (28,1 / 28,2: major 28, the old ACSI major,
# as drivers/block/atari_acsi.c registers it).
#
# The cpio is written by the kernel build's usr/gen_init_cpio from a list, the
# way the built-in initramfs is (initramfs/initramfs.list.in).
# See project/workflow/completed/20261204_busybox_userland.md.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mode=
while getopts "xeh" opt; do
  case $opt in
    x) mode=xip ;; e) mode=ext2 ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
shift $((OPTIND - 1))
[ -n "$mode" ] && [ $# -eq 1 ] || { echo "usage: $0 -x|-e DIR" >&2; exit 2; }
dir=$1
bb=$here/build/busybox
gen=$here/build/kbuild-st/usr/gen_init_cpio
for f in "$bb/busybox" "$bb/busybox.links"; do
  [ -f "$f" ] || { echo "missing $f (tools/busybox-build.sh)" >&2; exit 2; }
done

rm -rf "$dir/root" "$dir/INITRD.CPI" "$dir/nodes" "$dir/inittab" "$dir/initrd.list"
mkdir -p "$dir/root"

profile='export HOME=/root
export PATH=/bin:/sbin:/usr/bin
export PS1="stlx# "
'
nodes='/dev/console c 5 1
/dev/tty0 c 4 0
/dev/null c 1 3
/dev/zero c 1 5
/dev/acsi0 b 28 0
/dev/acsi0p1 b 28 1
/dev/acsi0p2 b 28 2'

if [ "$mode" = xip ]; then
  [ -x "$gen" ] || { echo "missing $gen (tools/kbuild.sh)" >&2; exit 2; }
  # the inittab: /proc first (hush re-executes itself through /proc/self/exe),
  # then kernel messages below KERN_ERR kept off the screen (a printk drawn
  # on the console while a key arrives loses an ACIA byte, see the item; the
  # first one is "random: crng init done", fed by the first keystrokes),
  # the ACSI partition on /root, the time since boot on /dev/console (the
  # NatFeats log in Hatari) for the boot-to-prompt number, then the shell on
  # the screen as a login shell (reads /etc/profile), started again when it
  # exits. poweroff/reboot/halt signal init, which runs the shutdown lines.
  cat > "$dir/inittab" <<'TAB'
::sysinit:/bin/mount -t proc proc /proc
::sysinit:/bin/dmesg -n 4
::sysinit:/bin/mount -t ext2 -o rw /dev/acsi0p2 /root
::sysinit:/bin/echo stlx init: uptime at init
::sysinit:/bin/cat /proc/uptime
::sysinit:/bin/echo stlx init: shell on /dev/tty0
tty0::respawn:-/bin/sh
::shutdown:/bin/sync
::shutdown:/bin/umount /root
TAB
  printf '%s' "$profile" > "$dir/profile"
  {
    echo "dir /dev 755 0 0"
    echo "$nodes" | while read -r p t maj min; do echo "nod $p 600 0 0 $t $maj $min"; done
    for d in /bin /sbin /usr /usr/bin /etc /proc /root /tmp; do echo "dir $d 755 0 0"; done
    echo "file /bin/busybox $bb/busybox 755 0 0"
    while read -r p; do
      case "$p" in ""|/bin/busybox) continue ;; esac
      echo "slink $p /bin/busybox 777 0 0"
    done < "$bb/busybox.links"
    echo "slink /init /bin/busybox 777 0 0"
    echo "file /etc/inittab $dir/inittab 644 0 0"
    echo "file /etc/profile $dir/profile 644 0 0"
  } > "$dir/initrd.list"
  "$gen" "$dir/initrd.list" > "$dir/INITRD.CPI"
  # the partition: only what persists; /root is its mount point in the ramfs
  mkdir -p "$dir/root/lost+found"
  printf 'the ACSI partition, mounted on /root by the inittab\n' > "$dir/root/README"
  printf 'INITRD.CPI: %d bytes (%d entries)\n' "$(stat -c %s "$dir/INITRD.CPI")" "$(grep -c . "$dir/initrd.list")"
else
  init=$here/build/userland/stlxinit
  [ -f "$init" ] || { echo "missing $init (tools/userbuild.sh)" >&2; exit 2; }
  r=$dir/root
  mkdir -p "$r/bin" "$r/sbin" "$r/usr/bin" "$r/etc" "$r/proc" "$r/root" "$r/tmp" "$r/dev"
  cp "$bb/busybox" "$r/bin/busybox" && chmod 755 "$r/bin/busybox"
  while read -r p; do
    case "$p" in ""|/bin/busybox) continue ;; esac
    ln -s /bin/busybox "$r$p"
  done < "$bb/busybox.links"
  cp "$init" "$r/init" && chmod 755 "$r/init"
  printf '%s' "$profile" > "$r/etc/profile"
  echo "$nodes" > "$dir/nodes"
  printf 'root: %d KB, %d links, nodes in %s\n' "$(du -sk "$r" | cut -f1)" "$(grep -c . "$bb/busybox.links")" "$dir/nodes"
fi
