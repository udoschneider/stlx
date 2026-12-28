#!/bin/bash
# The one-command build: from a clean checkout to a release directory with
# everything a user copies onto a TOS medium, and a disk image for SD cards.
#
# Usage: tools/build-all.sh [-o DIR]       default build/release
#
# Runs, in order, and stops at the first failure (exit status 1, the failing
# step named): tools/fetch-kernel.sh (the base at BASE plus kernel/patches),
# tools/kbuild.sh twice (the kernels without and with networking),
# tools/ttpbuild.sh (the two loaders),
# tools/uclibc-build.sh (the C library), tools/userbuild.sh (stlxinit, acsipart and the rest),
# tools/dropbear-build.sh (the SSH client), tools/busybox-build.sh
# twice (the shell's BusyBox and the installer's, userland/busybox-install.frag),
# tools/mkroot.sh -t (the ext2 root and ROOT.TGZ), tools/mkroot.sh -i
# (INSTALL.CPI), README.TXT, and tools/mkacsi-image.sh for disk.img. Nothing
# is compiled by hand; the container image is built on the first run and the
# toolchain volume must exist (docker/README.md), which is the one manual step.
#
# The release directory holds
#   LINUX.TTP     the TOS-side loader of the kernel without networking
#   VMLINUX.BIN   that kernel, which the installer runs on too
#   NETLINUX.TTP  the loader of the kernel with networking
#   NETLINUX.BIN  that kernel
#   INSTALL.CPI   the install initramfs (initrd=INSTALL.CPI)
#   ROOT.TGZ      the ext2 root, which the installer unpacks onto the partition
#   README.TXT    the install steps, in TOS terms, CR LF line ends
#   LINUX.CFG     LINUX.TTP's parameters when started without any: the
#                 boot line of the installed system (root=/dev/acsi0p2; the
#                 installer corrects the partition if it wrote another one)
#   NETLINUX.CFG  the same for NETLINUX.TTP
#   INSTALL.CFG   the install line: LINUX.TTP started with the parameter
#                 INSTALL.CFG boots the installer
#   disk.img      an ACSI image with these files on a FAT partition and the
#                 root already installed on an LNX partition: write it to an
#                 SD card for ACSI2STM / UltraSatan and boot, no installer
#                 needed; the straight path when a PC is at hand
# plus a sizes.txt with every file's size. The staging directories stay in
# build/ (build/release-root, build/release-install). The last step,
# tools/dist.sh, packages the release for the trip to a machine into
# build/dist/: stlx-<version>.zip, and stlx-<version>-floppy/ with the
# files as ARJ volumes on 720 KB disks (.st and .msa images, the unarchiver
# on disk 1); tools/floppy-test.sh checks the floppy set in Hatari, and
# tools/release-test.sh boots disk.img with both loaders.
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
step "the kernel without networking" "$here/tools/kbuild.sh"
step "the kernel with networking" "$here/tools/kbuild.sh" -n
step "the loaders" "$here/tools/ttpbuild.sh"
step "the C library without threads" "$here/tools/uclibc-build.sh"
step "user space" "$here/tools/userbuild.sh"
step "the SSH client" "$here/tools/dropbear-build.sh"
step "BusyBox for the shell" "$here/tools/busybox-build.sh"
step "BusyBox for the installer" "$here/tools/busybox-build.sh" -f "$here/userland/busybox-install.frag" -o "$here/build/busybox-install"
step "the ext2 root and ROOT.TGZ" "$here/tools/mkroot.sh" -t "$here/build/release-root"
step "the install initramfs" "$here/tools/mkroot.sh" -i "$here/build/release-install"

files="LINUX.TTP VMLINUX.BIN INSTALL.CPI ROOT.TGZ README.TXT LINUX.CFG INSTALL.CFG NETLINUX.TTP NETLINUX.BIN NETLINUX.CFG"
for f in $files disk.img sizes.txt; do rm -f "${out:?}/${f:?}"; done
cp "$here/build/loader/LINUX.TTP" "$out/LINUX.TTP" &&
cp "$here/build/kbuild-st/vmlinux.bin" "$out/VMLINUX.BIN" &&
cp "$here/build/loader/NETLINUX.TTP" "$out/NETLINUX.TTP" &&
cp "$here/build/kbuild-net/vmlinux.bin" "$out/NETLINUX.BIN" &&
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

There are two ways to start the same installed Linux:

   LINUX.TTP      without networking. About 1100 KB are free at the
                  prompt, for bigger programs or several at once.
   NETLINUX.TTP   with networking and ssh (sections G and H). About 400 KB
                  are free.

The files: LINUX.TTP starts the kernel VMLINUX.BIN from TOS. Started
without parameters it takes them from LINUX.CFG in its folder, which boots
the installed system. NETLINUX.TTP does the same with NETLINUX.BIN and
NETLINUX.CFG. LINUX.TTP started with the parameter INSTALL.CFG takes them
from that file instead, which boots the installer (INSTALL.CPI). ROOT.TGZ
is the Linux root the installer unpacks.

A. Prepare the disk with TOS tools
   1. Make a partition for Linux with your partitioning tool and give it the
      id LNX (or RAW). 8 MB is plenty; the installer accepts any size from
      2 MB. The installer writes only this partition; it never touches a
      GEM or BGM one, except LINUX.CFG and NETLINUX.CFG in step 5 if you
      say yes.
   2. The TOS partition you install from must be 8 MB or larger (Linux reads
      it as FAT16 only from that size). Copy LINUX.TTP, VMLINUX.BIN,
      LINUX.CFG, NETLINUX.TTP, NETLINUX.BIN, NETLINUX.CFG, INSTALL.CPI,
      INSTALL.CFG and ROOT.TGZ into one folder on it (STLX, say), from stlx-<version>.zip (STZip on the ST, or a PC
      with the card in a reader) or from the floppy set, section E.

B. Install
   3. From the desktop, open LINUX.TTP (double-click), type

        INSTALL.CFG

      into the parameter dialog and press Return: it reads INSTALL.CFG and
      boots the installer. On a Mega STE, to install at 16 MHz, remove the
      # before "cpu=16 cache=on" in INSTALL.CFG with a text editor first
      (and in LINUX.CFG and NETLINUX.CFG, for the system itself).

   4. The kernel boots and the installer lists the disk's partitions with
      their numbers, ids and sizes. Type the number of the LNX partition.
      It refuses any partition whose id is not LNX or RAW, and asks before
      writing over a partition that already holds something.
   5. It counts down from 5, formats the partition as ext2, unpacks
      ROOT.TGZ from the folder LINUX.TTP is in, writes the marker
      /etc/stlx-installed last and checks the result. Do not switch off
      until it says it is safe. LINUX.CFG and NETLINUX.CFG boot acsi0p2;
      if it installed onto another partition, it offers to write that one
      into both: answer yes.
      On an error it says why and leaves you in a shell; nothing outside
      the chosen partition is changed at any point.
   6. Press Return to reboot into TOS.

C. Boot Linux
   7. Open LINUX.TTP again, or NETLINUX.TTP for networking, and press
      Return. After 8 to 15 s a shell prompt
      appears; poweroff, reboot and shutdown [-h|-r] work from it. Alt+F2
      and Alt+F3 open two more terminals (each gets its shell when first
      shown), Alt+F1 returns. Tab completes commands and file names (twice:
      a list), the arrow keys recall the last 15 lines and edit them. If you answered no in step 5,
      type the line the installer printed instead (or put its partition
      into the two files):

        -- root=/dev/acsi0p2 rw rdinit=/none init=/init

      where acsi0p2 is the partition from step 4 (acsi0 = the first ACSI
      device, p2 = the second partition). Type the whole line: without
      rdinit=/none the kernel runs the installer's initramfs again, and
      without init=/init an older root runs BusyBox init, which fills the
      screen with "exited. Scheduling for restart". The desktop's dialog
      is too short for it on some TOS versions; EmuCON takes it.

D. SD cards (ACSI2STM, UltraSatan), with a PC at hand
   Write disk.img to the card instead (dd, or any raw image writer): it
   holds a TOS partition with these files and the installed Linux root on
   a second partition. Boot the ST from it, open LINUX.TTP or
   NETLINUX.TTP and press Return.

E. Floppies only
   The floppy set (stlx-<version>-floppy: disk1, disk2, ... as .st images
   for dd on a PC and .msa for an ST imager or Gotek, or the files of
   each diskN folder on a freshly formatted 720 KB disk) holds the same
   files as ARJ volumes, with the unarchiver on disk 1. Copy UNARJ.TTP
   from disk 1 into a folder on the hard disk, open it and type

        x -~k -y A:\STLX.ARJ

   Answer Y. When it asks to continue with the next volume, put in the
   next disk and answer Y again. The files land in a folder STLX inside
   the folder UNARJ.TTP is in; go on with step 3 from there.

F. Logging in over the modem port
   Add getty=ttyS0 to the end of the root= line in LINUX.CFG (or
   NETLINUX.CFG, for the kernel with networking). Linux then
   offers a login on the serial port at 19200 baud, 8N1: connect a
   terminal (or a PC with a null-modem cable) and log in as root, no
   password. Without the word the port stays free.

G. Networking over the modem port
   Start Linux with NETLINUX.TTP. With a PC on the other end of a null-modem cable running
   tools/slip-host.py from the stlx repository, type

        slipup

   It brings up sl0 (CSLIP, 19200 baud; "slipup -n" for a cable without
   RTS/CTS). Then ping 10.0.2.2 reaches the PC, and nc and telnet reach
   the internet by name through it. Not together with getty=ttyS0: the
   two need the same port.

H. SSH
   With the network up (section G), type

        ssh user@host

   The first time it asks you to type some keys: the ST has no other source
   of random numbers. Logging in then takes about 45 s at 16 MHz and
   90 s at 8 MHz. "ssh-keygen" makes a key and prints the line for the other
   machine's authorized_keys file. The host must offer Ed25519 (OpenSSH
   does). The program is Dropbear's client; its licence is in
   /usr/share/doc/dropbear.

If the TOS partition does not mount, it is probably smaller than 8 MB.
Sources, build scripts and the design record: the stlx repository.
TXT

# LINUX.CFG, NETLINUX.CFG and INSTALL.CFG: what LINUX.TTP and NETLINUX.TTP read
# when started without parameters, and LINUX.TTP with the one parameter
# INSTALL.CFG (the lines joined into one; # comments). userland/install.sh
# rewrites the root= word of the one uncommented root= line of the first two
# when it installs onto another partition, so keep that line's shape.
write_cfg() { # FILE linux|install
  local loader kernel=VMLINUX.BIN head
  loader=$(basename "$1" .CFG).TTP
  [ $loader != NETLINUX.TTP ] || kernel=NETLINUX.BIN
  head="$loader reads this file when it is started without
# parameters (press Return in the desktop's dialog)."
  [ "$2" = linux ] || head="LINUX.TTP reads this file when it is started with
# the parameter INSTALL.CFG (type it into the desktop's dialog)."
  {
    cat <<CFG
# $(basename "$1"): $head
# The lines are joined into one command line; a # starts a comment. Loader
# options first, then -- and the kernel command line. README.TXT has the
# steps.
$(if [ "$2" = linux ]; then echo "# It starts $kernel; a line kernel=NAME here starts another kernel."
  else echo "kernel=$kernel"; fi)
# Mega STE: remove the # below to run at 16 MHz with the cache on.
# cpu=16 cache=on
CFG
    if [ "$2" = linux ]; then
      cat <<CFG
--
# Boot the installed system; acsi0p2 is the partition the installer wrote
# (it corrects this line when it wrote another one). Add getty=ttyS0 to it
# for a login on the modem port (19200 8N1, user root, no password).
root=/dev/acsi0p2 rw rdinit=/none init=/init
CFG
    else
      cat <<CFG
# The installer runs from INSTALL.CPI.
initrd=INSTALL.CPI
CFG
    fi
  } | sed 's/$/\r/' > "$1"
}
write_cfg "$out/LINUX.CFG" linux
write_cfg "$out/NETLINUX.CFG" linux
write_cfg "$out/INSTALL.CFG" install

# disk.img: the TOS partition holds the release files; the root partition
# holds the installed root, with the marker a real install writes
boot=$here/build/release-boot
rm -rf "$boot" && mkdir -p "$boot" || exit 1
for f in $files; do cp "$out/$f" "$boot/" || exit 1; done
mkdir -p "$here/build/release-root/root/etc"
echo "stlx root written into disk.img by tools/build-all.sh" > "$here/build/release-root/root/etc/stlx-installed"
step "disk.img" "$here/tools/mkacsi-image.sh" -b 8 -r 8 -n "$here/build/release-root/nodes" "$out/disk.img" "$boot" "$here/build/release-root/root"

(cd "$out" && ls -l $files disk.img | awk '{printf "%-12s %10d bytes\n", $NF, $5}') | tee "$out/sizes.txt"
echo "== release in $out"

step "the distribution: the zip and the floppy set" "$here/tools/dist.sh" -r "$out"
cat "$here/build/dist/dist.txt"
echo "== distribution in $here/build/dist"
