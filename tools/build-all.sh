#!/bin/bash
# The one-command build: from a clean checkout to a release directory with
# everything a user copies onto a TOS medium, and a disk image for SD cards.
#
# Usage: tools/build-all.sh [-o DIR]       default build/release
#
# Runs, in order, and stops at the first failure (exit status 1, the failing
# step named): tools/fetch-kernel.sh (the base at BASE plus kernel/patches),
# tools/kbuild.sh (the kernel), tools/ttpbuild.sh (LINUX.TTP),
# tools/userbuild.sh (stlxinit, acsipart and the rest), tools/busybox-build.sh
# twice (the shell's BusyBox and the installer's, userland/busybox-install.frag),
# tools/mkroot.sh -t (the ext2 root and ROOT.TGZ), tools/mkroot.sh -i
# (INSTALL.CPI), README.TXT, and tools/mkacsi-image.sh for disk.img. Nothing
# is compiled by hand; the container image is built on the first run and the
# toolchain volume must exist (docker/README.md), which is the one manual step.
#
# The release directory holds
#   LINUX.TTP     the TOS-side loader
#   VMLINUX.BIN   the kernel
#   INSTALL.CPI   the install initramfs (initrd=INSTALL.CPI)
#   ROOT.TGZ      the ext2 root, which the installer unpacks onto the partition
#   README.TXT    the install steps, in TOS terms, CR LF line ends
#   disk.img      an ACSI image with these files on a FAT partition and the
#                 root already installed on an LNX partition: write it to an
#                 SD card for ACSI2STM / UltraSatan and boot, no installer
#                 needed; the straight path when a PC is at hand
# plus a sizes.txt with every file's size. The staging directories stay in
# build/ (build/release-root, build/release-install). The last step,
# tools/dist.sh, packages the release for the trip to a machine into
# build/dist/: stlx-<version>.zip, and stlx-<version>-floppy/ with the
# files as ARJ volumes on 720 KB disks (.st and .msa images, the unarchiver
# on disk 1); tools/floppy-test.sh checks the floppy set in Hatari.
# See project/workflow, the installer item (the initiative's fourth criterion)
# and the distribution item.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
out=$here/build/release
while getopts "o:h" opt; do
  case $opt in
    o) out=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
mkdir -p "$out" || exit 2
out=$(cd "$out" && pwd)
log=$out/build.log
: > "$log"

step() { # name, command...
  local name=$1; shift
  printf '== %s\n' "$name"
  if ! "$@" >> "$log" 2>&1; then
    echo "build-all: step '$name' failed; the log is $log, its tail:" >&2
    tail -n 20 "$log" >&2
    exit 1
  fi
}

step "fetch the kernel base and apply the patches" "$here/tools/fetch-kernel.sh"
step "kernel" "$here/tools/kbuild.sh"
step "loader" "$here/tools/ttpbuild.sh"
step "user space" "$here/tools/userbuild.sh"
step "BusyBox for the shell" "$here/tools/busybox-build.sh"
step "BusyBox for the installer" "$here/tools/busybox-build.sh" -f "$here/userland/busybox-install.frag" -o "$here/build/busybox-install"
step "the ext2 root and ROOT.TGZ" "$here/tools/mkroot.sh" -t "$here/build/release-root"
step "the install initramfs" "$here/tools/mkroot.sh" -i "$here/build/release-install"

rm -f "$out"/LINUX.TTP "$out"/VMLINUX.BIN "$out"/INSTALL.CPI "$out"/ROOT.TGZ "$out"/README.TXT "$out"/disk.img "$out"/sizes.txt
cp "$here/build/loader/LINUX.TTP" "$out/LINUX.TTP" &&
cp "$here/build/kbuild-st/vmlinux.bin" "$out/VMLINUX.BIN" &&
cp "$here/build/release-install/INSTALL.CPI" "$out/INSTALL.CPI" &&
cp "$here/build/release-root/ROOT.TGZ" "$out/ROOT.TGZ" || { echo "build-all: copying the files failed" >&2; exit 1; }

# README.TXT: what the user does on the ST, in TOS terms; CR LF for TOS editors
sed 's/$/\r/' > "$out/README.TXT" <<'TXT'
stlx: Linux on an Atari ST, STE or Mega STE without an MMU
=========================================================

What you need: a machine with 4 MB of RAM and a monochrome monitor, a hard
disk (or an ACSI2STM / UltraSatan with a card) with an Atari partition table,
and a TOS partitioning tool (CHZPart, HDDRIVER, ICD) if the disk has no free
partition yet.

A. Prepare the disk with TOS tools
   1. Make a partition for Linux with your partitioning tool and give it the
      id LNX (or RAW). 8 MB is plenty; the installer accepts any size from
      2 MB. The installer writes only this partition; it never touches a
      GEM or BGM one.
   2. The TOS partition you install from must be 8 MB or larger (Linux reads
      it as FAT16 only from that size). Put ROOT.TGZ into the root
      directory of that partition, not into a folder: the installer looks
      only there. LINUX.TTP, VMLINUX.BIN and INSTALL.CPI go into one
      folder of your choice on the same partition, or next to ROOT.TGZ.
      The four files come from stlx-<version>.zip (STZip on the ST, or a PC
      with the card in a reader) or from the floppy set, section E.

B. Install
   3. From the desktop, open LINUX.TTP (double-click; TOS asks for
      parameters) and type

        kernel=VMLINUX.BIN initrd=INSTALL.CPI -- console=tty0

      On a Mega STE add "cpu=16 cache=on" before the "--".
   4. The kernel boots and the installer lists the disk's partitions with
      their numbers, ids and sizes. Type the number of the LNX partition.
      It refuses any partition whose id is not LNX or RAW, and asks before
      writing over a partition that already holds something.
   5. It counts down from 5, formats the partition as ext2, unpacks
      ROOT.TGZ, writes the marker /etc/stlx-installed last and checks the
      result. Do not switch off until it says it is safe. On an error it
      says why and leaves you in a shell; nothing outside the chosen
      partition is changed at any point.
   6. Press Return to reboot into TOS.

C. Boot Linux
   7. Open LINUX.TTP again with

        kernel=VMLINUX.BIN -- root=/dev/acsi0p2 rw rdinit=/none init=/init

      where acsi0p2 is the partition from step 4 (acsi0 = the first ACSI
      device, p2 = the second partition). Type the whole line: the kernel
      puts its messages and the shell on the screen without a console=
      word, but without rdinit=/none it runs the installer's initramfs
      again, and without init=/init an older root runs BusyBox init, which
      fills the screen with "exited. Scheduling for restart". After 8 to
      15 s a shell prompt appears; poweroff and reboot work from it.

D. SD cards (ACSI2STM, UltraSatan), with a PC at hand
   Write disk.img to the card instead (dd, or any raw image writer): it
   holds a TOS partition with these files and the installed Linux root on
   a second partition. Boot the ST from it, open LINUX.TTP as in step 7.

E. Floppies only
   The floppy set (stlx-<version>-floppy: disk1, disk2, ... as .st images
   for dd on a PC and .msa for an ST imager or Gotek, or the files of
   each diskN folder on a freshly formatted 720 KB disk) holds the same
   files as ARJ volumes, with the unarchiver on disk 1. Copy UNARJ.TTP
   from disk 1 into a folder on the hard disk, open it and type

        x -~k -y A:\STLX.ARJ

   Answer Y. When it asks to continue with the next volume, put in the
   next disk and answer Y again. The files land in a folder STLX inside
   the folder UNARJ.TTP is in. Move ROOT.TGZ from there into the root
   directory of the partition (step 2), then go on with step 3 from the
   STLX folder.

If the TOS partition does not mount, it is probably smaller than 8 MB.
Sources, build scripts and the design record: the stlx repository.
TXT

# disk.img: the TOS partition holds the release files; the root partition
# holds the installed root, with the marker a real install writes
boot=$here/build/release-boot
rm -rf "$boot" && mkdir -p "$boot" || exit 1
cp "$out/LINUX.TTP" "$out/VMLINUX.BIN" "$out/INSTALL.CPI" "$out/ROOT.TGZ" "$out/README.TXT" "$boot/" || exit 1
mkdir -p "$here/build/release-root/root/etc"
echo "stlx root written into disk.img by tools/build-all.sh" > "$here/build/release-root/root/etc/stlx-installed"
step "disk.img" "$here/tools/mkacsi-image.sh" -b 8 -r 8 -n "$here/build/release-root/nodes" "$out/disk.img" "$boot" "$here/build/release-root/root"

(cd "$out" && ls -l LINUX.TTP VMLINUX.BIN INSTALL.CPI ROOT.TGZ README.TXT disk.img | awk '{printf "%-12s %10d bytes\n", $NF, $5}') | tee "$out/sizes.txt"
echo "== release in $out"

step "the distribution: the zip and the floppy set" "$here/tools/dist.sh" -r "$out"
cat "$here/build/dist/dist.txt"
echo "== distribution in $here/build/dist"
