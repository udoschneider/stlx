#!/bin/sh
# stlx installer: populate a Linux partition that TOS tools made with the ext2
# root, from the TOS partition the user started LINUX.TTP from.
#
# This is /init of INSTALL.CPI (tools/mkroot.sh -i), run by the kernel from
# the install initramfs; BusyBox here is userland/busybox.frag plus
# userland/busybox-install.frag, and acsipart (userland/acsipart.c) reads the
# AHDI table the way the kernel numbers it. TOS owns the disk layout and the
# file transport: the user made a free partition with a TOS partitioner
# (CHZPart, HDDRIVER, ICD) typed LNX, copied LINUX.TTP, VMLINUX.BIN,
# INSTALL.CPI and ROOT.TGZ onto a TOS partition, and started the loader with
# "kernel=VMLINUX.BIN initrd=INSTALL.CPI -- console=tty0". This script does
# the rest and never writes outside the partition it was told to fill:
#
#   1. prints every ACSI disk's partition table (number, id, size, TOS /
#      Linux, what the first blocks hold) and asks for the target;
#   2. refuses a target whose id is not LNX or RAW (nothing overrides this:
#      a TOS partition holds the only copy of TOS, the kernel and this
#      installer), one whose extent runs past the device, and any table
#      acsipart and the kernel disagree about;
#   3. asks before writing over an ext2 that carries /etc/stlx-installed (a
#      finished install) or a FAT or other data; an ext2 without the marker
#      is an interrupted install and the offer is to redo it;
#   4. finds ROOT.TGZ on a TOS partition (mounted read-only, never written);
#   5. says what it will do, counts down 5 s, then mkfs.ext2 -L stlxroot,
#      gunzip -c | tar -x, install.log into the new root, sync, and the
#      marker /etc/stlx-installed last, so a root without it is one the
#      power went out on;
#   6. unmounts, mounts again read-only and checks /init and the marker
#      before saying "done".
#
# "install=acsiDpN" on the kernel command line (the kernel hands init
# "key=value" words as environment) names the target without the question,
# "install=acsiDpN,force" also answers yes to the overwrite questions and
# powers off when done: the unattended Hatari run of tools/install-test.sh.
# The id check stands under force as well, and the target, its id and the
# countdown are printed on every path, because a command line copied from
# the test onto a real machine must not wipe anything silently.
#
# Output goes to the ST screen (/dev/tty0) and, when /dev/console is some
# other console (Hatari's NatFeats log), there too, prefixed "stlx install:",
# which is what the test greps. On any error the script says why and drops
# to a shell on the screen instead of rebooting; a reboot would land in TOS
# and start the installer again. See project/workflow, the installer item.

TTY=/dev/tty0
LOG=
MARKER=/etc/stlx-installed
LABEL=stlxroot
TOS=/mnt/tos
TARGET=/mnt/target
LOGFILE=/tmp/install.log
phase=reading

mount -t proc proc /proc 2>/dev/null
# kernel messages below KERN_ERR stay off the screen: a printk drawn while a
# key arrives loses the key (the console item's limit)
dmesg -n 4 2>/dev/null
# /dev/console is the last console= given; when it is not the screen, every
# line goes there as well (Hatari: console=tty0 console=nfcon)
if ! grep -q '^tty0 .*C' /proc/consoles 2>/dev/null; then
	LOG=/dev/console
fi
if ! : > $TTY 2>/dev/null; then
	TTY=/dev/console
	LOG=
fi

say() {
	echo "$*" > $TTY
	echo "$*" >> $LOGFILE
	[ -z "$LOG" ] || echo "stlx install: $*" > $LOG
}

shell() {
	say "a shell on the screen; the log is $LOGFILE. poweroff -f or reboot -f when done."
	while :; do
		sh < $TTY > $TTY 2>&1
	done
}

fail() {
	say "refused: $*"
	case $phase in
	reading) say "nothing on the disk was changed." ;;
	writing) say "$target may be half written (no $MARKER): run the installer again." ;;
	esac
	shell
}

ask() { # prompt -> $ans; under force: yes
	if [ -n "$force" ]; then
		say "$1 (force: yes)"
		ans=yes
		return
	fi
	printf '%s ' "$1" > $TTY
	read -r ans < $TTY
	echo "$1 $ans" >> $LOGFILE
}

mb() { # sectors -> "N MB" (one decimal below 10 MB)
	if [ "$1" -ge 20480 ]; then
		echo "$(($1 / 2048)) MB"
	else
		echo "$(($1 / 2048)).$(($1 % 2048 * 10 / 2048)) MB"
	fi
}

# ---- the table --------------------------------------------------------------

disks=
while read -r maj min blocks name; do
	case $name in acsi[0-9]) disks="$disks $name" ;; esac
done < /proc/partitions
[ -n "$disks" ] || fail "no ACSI disk found (/proc/partitions)"

: > /tmp/table
for d in $disks; do
	acsipart /dev/$d > /tmp/table.$d 2> /tmp/acsipart.err
	st=$?
	cat /tmp/acsipart.err >> $LOGFILE
	case $st in
	0) ;;
	1) say "$d: no Atari partition table"; continue ;;
	3) while read -r l; do say "  $l"; done < /tmp/table.$d
	   fail "$d: the partition table read here differs from the kernel's (the lines above; /proc/partitions has 1 KB blocks)" ;;
	*) fail "$d: acsipart failed ($st): $(cat /tmp/acsipart.err)" ;;
	esac
	while read -r n id start size kind content check extra; do
		[ "$n" != disk ] || continue
		echo "$d $n $id $start $size $kind $content $check $extra"
	done < /tmp/table.$d >> /tmp/table
done
[ -s /tmp/table ] || fail "no Atari partition table on any ACSI disk"

say "stlx installer. Partitions (as the kernel numbers them):"
say "  partition  id   size      kind   holds"
while read -r d n id start size kind content check extra; do
	say "  $(printf '%-9s  %-3s  %-8s  %-5s  %s%s' "${d}p$n" "$id" "$(mb "$size")" "$kind" "$content" "${extra:+ ($extra)}")"
done < /tmp/table
cat /tmp/table >> $LOGFILE

# ---- the target -------------------------------------------------------------

force=
target=${install%%,*}
case $install in *,force|force,*|*,force,*) force=1 ;; esac
if [ -z "$target" ]; then
	ask "Install to which partition (acsi0p2, or a number on acsi0)?"
	target=$ans
fi
case $target in
[0-9]|1[0-5]) target=acsi0p$target ;;
acsi[0-9]p[0-9]|acsi[0-9]p1[0-5]) ;;
*) fail "'$target' is not a partition (acsiDpN)" ;;
esac
tdisk=${target%p*}
tnum=${target##*p}
line=$(grep "^$tdisk $tnum " /tmp/table)
[ -n "$line" ] || fail "$target is not in the table"
set -- $line
tid=$3 tstart=$4 tsize=$5 tkind=$6 tcontent=$7 tcheck=$8 textra=$9

say "target: $target, id $tid, $(mb "$tsize") at sector $tstart, holds $tcontent${force:+ (force)}"
case $tid in
LNX|RAW) ;;
*) fail "$target has id $tid: the installer writes only LNX or RAW partitions (a TOS partition holds TOS, the kernel and this installer); make one with a TOS partitioner" ;;
esac
[ "$textra" != beyond-end ] || fail "$target runs past the end of $tdisk: the partition table is wrong"
[ "$tcheck" = ok ] || fail "$target: the kernel's size differs ($tcheck)"
[ "$tsize" -ge 4096 ] || fail "$target is $(mb "$tsize"); the root needs 2 MB at least"
[ -b /dev/$target ] || fail "/dev/$target is missing from the install initramfs"

mkdir -p $TARGET $TOS
case $tcontent in
ext2)
	if mount -t ext2 -o ro /dev/$target $TARGET 2>>$LOGFILE; then
		if [ -f $TARGET$MARKER ]; then
			say "$target holds an installed stlx root: $(cat $TARGET$MARKER)"
			umount $TARGET
			ask "Write over it? Type yes to continue:"
		else
			say "$target holds an ext2 filesystem without $MARKER: an interrupted install."
			umount $TARGET
			ask "Redo the install? Type yes to continue:"
		fi
	else
		say "$target has an ext2 signature but does not mount."
		ask "Write over it? Type yes to continue:"
	fi
	[ "$ans" = yes ] || fail "not confirmed"
	;;
fat|data)
	say "$target holds $tcontent, not an stlx root."
	ask "Write over it? Type yes to continue:"
	[ "$ans" = yes ] || fail "not confirmed"
	;;
empty) ;;
*) fail "$target: cannot read its first blocks ($tcontent)" ;;
esac

# ---- the source -------------------------------------------------------------

source=
while read -r d n id start size kind content check extra; do
	[ "$kind" = TOS ] && [ "$content" = fat ] || continue
	[ "${d}p$n" != "$target" ] || continue
	if mount -t msdos -o ro /dev/${d}p$n $TOS 2>>$LOGFILE; then
		if [ -f $TOS/ROOT.TGZ ]; then
			source=${d}p$n
			break
		fi
		umount $TOS
	else
		say "${d}p$n: FAT does not mount (a TOS partition must be 8 MB or more to be FAT16 to Linux)"
	fi
done < /tmp/table
[ -n "$source" ] || fail "no TOS partition with ROOT.TGZ found; copy it next to LINUX.TTP"
set -- $(ls -l $TOS/ROOT.TGZ)
say "source: $source:\\ROOT.TGZ ($(($5 / 1024)) KB)"

# ---- writing ----------------------------------------------------------------

if [ -z "$force" ]; then
	ask "Format $target (id $tid, $(mb "$tsize")) as ext2 and unpack the root onto it? Type yes:"
	[ "$ans" = yes ] || fail "not confirmed"
fi
say "Writing $target in 5 s. Do not power off until this says it is safe."
n=5
while [ $n -gt 0 ]; do
	echo "  $n" > $TTY
	sleep 1
	n=$((n - 1))
done
phase=writing

say "mkfs.ext2 -L $LABEL /dev/$target"
mkfs.ext2 -F -L $LABEL /dev/$target >> $LOGFILE 2>&1 || fail "mkfs.ext2 failed ($?)"
mount -t ext2 /dev/$target $TARGET 2>>$LOGFILE || fail "the new ext2 does not mount"
say "unpacking ROOT.TGZ"
cd $TARGET || fail "cd $TARGET"
gunzip -c $TOS/ROOT.TGZ | tar -x 2>>$LOGFILE || fail "tar failed: the root is incomplete"
cd /
[ -x $TARGET/init ] && [ -x $TARGET/bin/busybox ] || fail "the unpacked root lacks /init or /bin/busybox"
mkdir -p $TARGET/etc
cat $LOGFILE > $TARGET/install.log
sync
read -r uptime idle < /proc/uptime
echo "stlx root installed from $source:\\ROOT.TGZ onto $target, label $LABEL, $uptime s after boot" > $TARGET$MARKER
sync
umount $TARGET || fail "umount $TARGET"
umount $TOS

mount -t ext2 -o ro /dev/$target $TARGET 2>>$LOGFILE || fail "the installed root does not mount again"
[ -x $TARGET/init ] || fail "the installed root has no /init"
[ -f $TARGET$MARKER ] || fail "the installed root has no $MARKER"
umount $TARGET
sync
phase=done

say "done: $target holds the stlx root (label $LABEL). It is safe to power off."
say "Boot it with: LINUX.TTP kernel=VMLINUX.BIN -- console=tty0 root=/dev/$target rw rdinit=/none init=/init"
if [ -n "$force" ]; then
	poweroff -f
fi
ask "Press Enter to reboot into TOS, or type s for a shell:"
[ "$ans" = s ] || reboot -f
shell
