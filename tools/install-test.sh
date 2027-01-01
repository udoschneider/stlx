#!/bin/bash
# The installer check: in headless Hatari, install the ext2 root onto a blank
# LNX partition from the TOS partition, boot the result twice, then walk the
# interactive path and every refusal the installer promises, each as its own
# run with its own exit code.
#
# Usage: tools/install-test.sh [options]
#   -d DIR    work directory (default build/install-test): the staged root
#             and install initramfs, the images, one log, .out and screenshot
#             set per run
#   -o OPTS   loader options for the Mega STE runs (default "cpu=16 cache=on")
#   -r RUNS   only these runs, space separated (default all, in order):
#             install boot2 boot3 interactive id extent marker redo xgm folder
#             (a run that needs the installed image makes it first)
#
# Runs (tools/hatari-ttp-boot.sh, the interactive ones driven through the
# control socket by tools/shell-drive.py, the ST screen read off screenshots):
#   install     a fresh image (tools/mkacsi-image.sh -E: the TOS partition
#               with LINUX.TTP, VMLINUX.BIN, INSTALL.CPI, ROOT.TGZ, a blank
#               LNX partition), booted with initrd=INSTALL.CPI and
#               install=acsi0p2,force: the log must say "stlx install: done",
#               and the TOS partition's checksum must not change
#   boot2       the same image with root=/dev/acsi0p2: the hush prompt on the
#               screen, /etc/stlx-installed shown, a marker file written
#   boot3       the same image again: the marker file is there
#   interactive the same (installed) image, no install= on the command line:
#               the table on the screen, the partition number typed, the
#               overwrite question answered yes, the format question
#               answered yes, "done", the shell taken, poweroff
#   id          install=acsi0p1,force: the GEM partition is refused, force or
#               not, with a shell afterwards and the TOS partition unchanged
#   extent      an image cut short so that acsi0p2 runs past the device:
#               refused ("runs past the end"), a shell afterwards
#   marker      install=acsi0p2 without force on the installed image: the
#               overwrite question answered no: refused, a shell afterwards
#   redo        an image whose LNX partition holds an ext2 without the
#               marker (an interrupted install): the redo offered, answered
#               yes, the install completes
#   xgm         an image with an XGM chain (tools/mkacsi-image.sh -X): the
#               installer's table agrees with the kernel's (acsipart's check,
#               else it refuses) and lists p3 RAW and p4 LNX; the root is
#               installed onto acsi0p4 in the chain and booted from there
#   folder      the files in a folder STLX with LINUX.CFG and NETLINUX.CFG
#               (root= pointing at a wrong partition on purpose), INSTALL.CFG and no ROOT.TGZ
#               in the root directory: the loader is started with the one
#               parameter INSTALL.CFG, whose kernel line carries
#               install=acsi0p2,force,cfg; the installer finds ROOT.TGZ
#               through the folder the loader names, puts the partition it
#               wrote into both files' root= lines and leaves every other
#               byte of the TOS partition's files alone (checked with mtools
#               on the host); then the image boots with an empty parameter
#               line, through LINUX.CFG, to the prompt
#
# Exit status: 0 all passed; 1 setup (a missing build, an image that could
# not be made); 2 the unattended install did not finish; 3 the installed root
# did not boot to the prompt, show the marker or keep the file; 4 the TOS
# partition changed; 5 the interactive path failed; 6 the id refusal failed;
# 7 the extent refusal failed; 8 the marker refusal failed; 9 the redo failed;
# 10 the XGM run failed; 11 the folder run failed. The first failure's code is returned after the
# remaining runs were skipped; results.txt in DIR lists every run's verdict.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
dir=$bld/install-test
opts="cpu=16 cache=on"
runs="install boot2 boot3 interactive id extent marker redo xgm folder"
while getopts "d:o:r:h" opt; do
  case $opt in
    d) dir=$OPTARG ;; o) opts=$OPTARG ;; r) runs=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done

kernel=$bld/kbuild-st/vmlinux.bin
ttp=$bld/loader/LINUX.TTP
for f in "$kernel" "$ttp" "$bld/busybox/busybox" "$bld/busybox-install/busybox" \
         "$bld/userland/stlxinit" "$bld/userland/acsipart"; do
  [ -f "$f" ] || { echo "missing $f (tools/build-all.sh builds everything)" >&2; exit 1; }
done
boot=$here/tools/hatari-ttp-boot.sh
drive=$here/tools/shell-drive.py
text=$here/tools/screen-text.py
console="console=tty0 console=nfcon debug=nfcon"
rootcmd="$console root=/dev/acsi0p2 rw rdinit=/none init=/init"
boot_mb=8
tos_sectors=$((boot_mb * 2048 - 1))

mkdir -p "$dir" || exit 1
rm -f "$dir"/*.log "$dir"/*.out "$dir"/*.png "$dir"/*.drive "$dir/results.txt"
echo "== staging the root, ROOT.TGZ and INSTALL.CPI"
"$here/tools/mkroot.sh" -t "$dir/root" > "$dir/stage.txt" && "$here/tools/mkroot.sh" -i "$dir/inst" >> "$dir/stage.txt" || exit 1
rm -rf "$dir/boot" && mkdir -p "$dir/boot" || exit 1
cp "$ttp" "$dir/boot/LINUX.TTP" && cp "$kernel" "$dir/boot/VMLINUX.BIN" &&
cp "$dir/inst/INSTALL.CPI" "$dir/root/ROOT.TGZ" "$dir/boot/" || exit 1
printf '#Z 01 C:\\LINUX.TTP@\r\n' > "$dir/boot/EMUDESK.INF"
cat "$dir/stage.txt"

decode() { python3 -I "$text" "$1" 2>/dev/null | grep -v '^screen-text' | sed 's/^[0-9]*|//'; }
has() { python3 -I "$text" -q -e "$2" "$1" >/dev/null 2>&1; }
tos_sum() { dd if="$1" bs=512 skip=1 count=$tos_sectors status=none | sha256sum | cut -d' ' -f1; }
blank_image() { "$here/tools/mkacsi-image.sh" -E -b $boot_mb -r 8 "$@" > /dev/null 2>&1; }

# an installer run: image, name, the command line after the console options,
# then a scenario on stdin for the driver (none: unattended, -e "done")
install_run() { # image name "cmdline tail" [scenario]
  local img=$1 name=$2 tail=$3 scen=${4:-}
  if [ -z "$scen" ]; then
    "$boot" -I "$img" -i INSTALL.CPI -o "$opts" -e "stlx install: done" -n 60000 \
      -l "$dir/$name.log" -- $console $tail > "$dir/$name.out" 2>&1
  else
    $scen > "$dir/$name.drive"
    STLX_DRIVE=$dir/$name.drive "$boot" -I "$img" -i INSTALL.CPI -K "$drive" -s "$dir/$name.png" -n 60000 \
      -o "$opts" -l "$dir/$name.log" -- $console $tail > "$dir/$name.out" 2>&1 || return $?
    driven_to_end "$dir/$name.log"
  fi
}
# a driven run ends with the driver typing poweroff; a driver that timed out
# on a step says so in the log and the boot script still exits 0
driven_to_end() { # log
  grep -q 'shell-drive: typed "poweroff' "$1" || { grep -h "shell-drive: timeout\|shell-drive: no " "$1" | head -2 >&2; return 1; }
}
# a boot of the installed root, driven
root_run() { # image name scenario
  local img=$1 name=$2 scen=$3
  $scen > "$dir/$name.drive"
  STLX_DRIVE=$dir/$name.drive "$boot" -I "$img" -R -K "$drive" -s "$dir/$name.png" -n 60000 \
    -o "$opts" -l "$dir/$name.log" -- $rootcmd > "$dir/$name.out" 2>&1 || return $?
  driven_to_end "$dir/$name.log"
}
# with -r, a later run may need the installed image the install run makes
ensure_installed() {
  [ -f "$img" ] && grep -q "stlx install: done" "$dir/install.log" 2>/dev/null && return 0
  echo "   (making and installing the image first)"
  blank_image "$img" "$dir/boot" && install_run "$img" install "install=acsi0p2,force"
}
# the refusal runs end in the installer's shell: the driver waits for the
# refusal line in the log, then for the shell's prompt on the screen, and
# powers off from it
refusal_scenario() { # the refusal text, the screenshot name
  printf 'wait-log stlx install: refused: %s\nwait-screen / #\nshot %s\ntype poweroff -f\n' "$1" "$2"
}
scenario_id() { refusal_scenario "acsi0p1 has id GEM" id-shell; }
scenario_extent() { refusal_scenario "acsi0p2 runs past the end" extent-shell; }
# the countdown, the target and its id must be printed on every path
printed_target() { # log, target, id
  grep -q "stlx install: target: $2, id $3" "$1" && grep -q "stlx install: Writing $2 in 5 s" "$1"
}

verdict() { echo "$1: $2" | tee -a "$dir/results.txt"; }
code=0
want() { [[ " $runs " == *" $1 "* ]]; }

# ---- install: unattended onto a blank partition -------------------------------
img=$dir/disk.img
if want install; then
  echo "== install: unattended, install=acsi0p2,force onto a blank LNX partition"
  blank_image "$img" "$dir/boot" || { echo "the image could not be made" >&2; exit 1; }
  before=$(tos_sum "$img")
  if install_run "$img" install "install=acsi0p2,force" && printed_target "$dir/install.log" acsi0p2 LNX &&
     grep -q "stlx install: mkfs.ext2 -L stlxroot /dev/acsi0p2" "$dir/install.log"; then
    verdict install "passed ($(grep -o 'stlx install: done.*' "$dir/install.log" | head -1))"
  else
    verdict install "FAILED (see $dir/install.log)"; code=2
  fi
  if [ "$(tos_sum "$img")" = "$before" ]; then
    verdict "tos-partition" "unchanged by the install (sha256 $before)"
  else
    verdict "tos-partition" "CHANGED by the install"; [ $code -eq 0 ] && code=4
  fi
fi

# ---- boot2, boot3: the installed root ------------------------------------------
scenario_boot2() {
  cat <<'EOF'
wait-log stlx init: shell on /dev/tty1
wait-screen / #
type cat /etc/stlx-installed; echo ok-"0"
wait-screen ok-0
shot boot2-marker
type echo stlx survived the reboot > /root/marker; sync; cat /root/marker; echo ok-"1"
wait-screen ok-1
shot boot2-file
type poweroff
EOF
}
scenario_boot3() {
  cat <<'EOF'
wait-log stlx init: shell on /dev/tty1
wait-screen / #
type cat /root/marker; echo ok-"0"
wait-screen ok-0
shot boot3-file
type poweroff
EOF
}
if want boot2 && [ $code -eq 0 ]; then
  echo "== boot2: the installed root, root=/dev/acsi0p2, the prompt and a file written"
  ensure_installed || exit 1
  if root_run "$img" boot2 scenario_boot2 && has "$dir/boot2-marker.png" "stlx root installed from acsi0p1" &&
     has "$dir/boot2-file.png" "stlx survived the reboot"; then
    verdict boot2 "passed (prompt, /etc/stlx-installed shown, file written)"
  else
    verdict boot2 "FAILED (see $dir/boot2.log)"; code=3
  fi
fi
if want boot3 && [ $code -eq 0 ]; then
  echo "== boot3: the same image again, the file is there"
  ensure_installed || exit 1
  if root_run "$img" boot3 scenario_boot3 && has "$dir/boot3-file.png" "stlx survived the reboot"; then
    verdict boot3 "passed (the file is present after the third boot)"
  else
    verdict boot3 "FAILED (see $dir/boot3.log)"; code=3
  fi
fi

# ---- interactive: the table, the number, yes, yes, done, the shell --------------
scenario_interactive() {
  cat <<'EOF'
wait-screen Install to which partition
shot interactive-table
type 2
wait-screen Write over it? Type yes
type yes
wait-screen unpack the root onto it? Type yes
type yes
wait-log stlx install: done
wait-screen type s for a shell
type s
wait-screen / #
shot interactive-shell
type poweroff -f
EOF
}
if want interactive && [ $code -eq 0 ]; then
  echo "== interactive: no install= on the command line, typed through the control socket"
  ensure_installed || exit 1
  if install_run "$img" interactive "" scenario_interactive && has "$dir/interactive-table.png" "acsi0p1    GEM" &&
     has "$dir/interactive-table.png" "acsi0p2    LNX" && has "$dir/interactive-table.png" "ext2" &&
     printed_target "$dir/interactive.log" acsi0p2 LNX && grep -q "stlx install: done" "$dir/interactive.log"; then
    verdict interactive "passed (table shown, number and two yes typed, done, shell)"
  else
    verdict interactive "FAILED (see $dir/interactive.log)"; code=5
  fi
fi

# ---- id: a GEM partition is refused, force or not -------------------------------
if want id && [ $code -eq 0 ]; then
  echo "== id: install=acsi0p1,force must be refused"
  ensure_installed || exit 1
  before=$(tos_sum "$img")
  if install_run "$img" id "install=acsi0p1,force" scenario_id && has "$dir/id-shell.png" "/ #" &&
     grep -q "stlx install: target: acsi0p1, id GEM" "$dir/id.log" &&
     grep -q "stlx install: nothing on the disk was changed" "$dir/id.log" &&
     ! grep -q "stlx install: mkfs" "$dir/id.log" && [ "$(tos_sum "$img")" = "$before" ]; then
    verdict id "passed (refused with the id, nothing written, a shell afterwards)"
  else
    verdict id "FAILED (see $dir/id.log)"; code=6
  fi
fi

# ---- extent: a partition running past the device ---------------------------------
if want extent && [ $code -eq 0 ]; then
  echo "== extent: acsi0p2 runs past the end of the device"
  short=$dir/short.img
  blank_image "$short" "$dir/boot" || exit 1
  truncate -s $(( $(stat -c %s "$short") - 2 * 1024 * 1024 )) "$short"
  if install_run "$short" extent "install=acsi0p2,force" scenario_extent && has "$dir/extent-shell.png" "/ #" &&
     grep -q "beyond-end" "$dir/extent.log" && ! grep -q "stlx install: mkfs" "$dir/extent.log"; then
    verdict extent "passed (beyond-end flagged, refused, a shell afterwards)"
  else
    verdict extent "FAILED (see $dir/extent.log)"; code=7
  fi
fi

# ---- marker: an installed root is not overwritten without yes -----------------------
scenario_marker() {
  cat <<'EOF'
wait-screen Write over it? Type yes
type no
wait-log stlx install: refused: not confirmed
wait-screen / #
shot marker-shell
type poweroff -f
EOF
}
if want marker && [ $code -eq 0 ]; then
  echo "== marker: install=acsi0p2 without force on the installed root, answered no"
  ensure_installed || exit 1
  if install_run "$img" marker "install=acsi0p2" scenario_marker &&
     grep -q "stlx install: acsi0p2 holds an installed stlx root" "$dir/marker.log" &&
     ! grep -q "stlx install: mkfs" "$dir/marker.log"; then
    verdict marker "passed (the installed root recognised, no not accepted, a shell afterwards)"
  else
    verdict marker "FAILED (see $dir/marker.log)"; code=8
  fi
fi

# ---- redo: an ext2 without the marker is an interrupted install ----------------------
scenario_redo() {
  cat <<'EOF'
wait-screen Redo the install? Type yes
type yes
wait-screen unpack the root onto it? Type yes
type yes
wait-log stlx install: done
wait-screen type s for a shell
type s
wait-screen / #
type poweroff -f
EOF
}
if want redo && [ $code -eq 0 ]; then
  echo "== redo: an ext2 root partition without the marker"
  half=$dir/half.img
  mkdir -p "$dir/empty"
  "$here/tools/mkacsi-image.sh" -b $boot_mb -r 8 "$half" "$dir/boot" "$dir/empty" > /dev/null 2>&1 || exit 1
  if install_run "$half" redo "install=acsi0p2" scenario_redo &&
     grep -q "stlx install: acsi0p2 holds an ext2 filesystem without /etc/stlx-installed" "$dir/redo.log" &&
     grep -q "stlx install: done" "$dir/redo.log"; then
    verdict redo "passed (interrupted install recognised, redo offered and done)"
  else
    verdict redo "FAILED (see $dir/redo.log)"; code=9
  fi
fi

# ---- xgm: the chain numbered as the kernel numbers it, installed onto p4 ---------------
scenario_xgm_boot() {
  cat <<'EOF'
wait-log stlx init: shell on /dev/tty1
wait-screen / #
type cat /etc/stlx-installed; echo ok-"0"
wait-screen ok-0
shot xgm-marker
type poweroff
EOF
}
if want xgm && [ $code -eq 0 ]; then
  echo "== xgm: an XGM chain, the table checked against the kernel, the root onto acsi0p4"
  xgm=$dir/xgm.img
  blank_image -X "$xgm" "$dir/boot" || exit 1
  ok=
  if install_run "$xgm" xgm "install=acsi0p4,force" && grep -q "stlx install:   acsi0p3    RAW" "$dir/xgm.log" &&
     grep -q "stlx install:   acsi0p4    LNX" "$dir/xgm.log" && grep -q "AHDI p1 p2 XGM< p3 p4 >" "$dir/xgm.log" &&
     printed_target "$dir/xgm.log" acsi0p4 LNX; then
    scenario_xgm_boot > "$dir/xgm-boot.drive"
    if STLX_DRIVE=$dir/xgm-boot.drive "$boot" -I "$xgm" -R -K "$drive" -s "$dir/xgm-boot.png" -n 60000 -o "$opts" \
         -l "$dir/xgm-boot.log" -- $console root=/dev/acsi0p4 rw rdinit=/none init=/init > "$dir/xgm-boot.out" 2>&1 &&
       driven_to_end "$dir/xgm-boot.log" && has "$dir/xgm-marker.png" "onto acsi0p4"; then
      ok=1
    fi
  fi
  if [ -n "$ok" ]; then
    verdict xgm "passed (p3 RAW and p4 LNX in the chain, the kernel agreed, root installed on p4 and booted)"
  else
    verdict xgm "FAILED (see $dir/xgm.log, $dir/xgm-boot.log)"; code=10
  fi
fi

# ---- folder: everything in \STLX, installed through INSTALL.CFG, LINUX.CFG corrected, booted by it ----
write_cfg_fixture() { # FILE: the shipped shape, root= on a wrong partition so the installer must fix it
  sed 's/$/\r/' > "$1" <<'CFG'
# test fixture: the shape tools/build-all.sh ships, no kernel= in it
# cpu=16 cache=on
--
# the installer corrects the partition on the next line (not on this one: root=/dev/acsi0p7)
root=/dev/acsi0p9 rw rdinit=/none init=/init
CFG
}
folder_install_line="$console install=acsi0p2,force,cfg"
write_install_cfg() { # FILE
  { printf 'kernel=VMLINUX.BIN %s\n# the installer\ninitrd=INSTALL.CPI\n--\n%s\n' "$opts" "$folder_install_line"; } |
    sed 's/$/\r/' > "$1"
}
scenario_folder_boot() {
  cat <<'EOF'
wait-screen / #
type cat /etc/stlx-installed; echo ok-"0"
wait-screen ok-0
shot folder-marker
type poweroff
EOF
}
if want folder && [ $code -eq 0 ]; then
  echo "== folder: files in \STLX, started with INSTALL.CFG, LINUX.CFG corrected, booted through it"
  fimg=$dir/folder.img
  rm -rf "$dir/fboot" && mkdir -p "$dir/fboot/STLX" || exit 1
  cp "$dir/boot/LINUX.TTP" "$dir/boot/VMLINUX.BIN" "$dir/boot/INSTALL.CPI" "$dir/boot/ROOT.TGZ" "$dir/fboot/STLX/" || exit 1
  write_cfg_fixture "$dir/fboot/STLX/LINUX.CFG"
  { cat "$dir/fboot/STLX/LINUX.CFG"; printf '# the second file\r\n'; } > "$dir/fboot/STLX/NETLINUX.CFG"
  write_install_cfg "$dir/fboot/STLX/INSTALL.CFG"
  sed -e 's|^root=/dev/acsi0p9|root=/dev/acsi0p2|' "$dir/fboot/STLX/LINUX.CFG" > "$dir/folder-cfg.want"
  sed -e 's|^root=/dev/acsi0p9|root=/dev/acsi0p2|' "$dir/fboot/STLX/NETLINUX.CFG" > "$dir/folder-netcfg.want"
  printf '#Z 01 C:\\STLX\\LINUX.TTP@\r\n' > "$dir/fboot/EMUDESK.INF"
  blank_image "$fimg" "$dir/fboot" || exit 1
  ok=
  if "$boot" -I "$fimg" -P INSTALL.CFG -e "stlx install: done" -n 60000 \
       -l "$dir/folder.log" -- $folder_install_line > "$dir/folder.out" 2>&1 &&
     grep -q "^LINUX.TTP: INSTALL.CFG: kernel=VMLINUX.BIN" "$dir/folder.log" &&
     grep -q "stlx install: LINUX.TTP was started from /STLX" "$dir/folder.log" &&
     grep -q "stlx install: source: acsi0p1 /STLX/ROOT.TGZ" "$dir/folder.log" &&
     grep -q "stlx install: LINUX.CFG written" "$dir/folder.log" &&
     grep -q "stlx install: NETLINUX.CFG written" "$dir/folder.log"; then
    # the TOS partition starts at sector 1; its files as the host reads them
    MTOOLS_NO_VFAT=1 mtype -i "$fimg@@512" ::/STLX/LINUX.CFG > "$dir/folder-cfg.got" 2>/dev/null
    same=1
    MTOOLS_NO_VFAT=1 mtype -i "$fimg@@512" ::/STLX/NETLINUX.CFG 2>/dev/null | cmp -s - "$dir/folder-netcfg.want" || same=
    MTOOLS_NO_VFAT=1 mtype -i "$fimg@@512" ::/STLX/INSTALL.CFG 2>/dev/null | cmp -s - "$dir/fboot/STLX/INSTALL.CFG" || same=
    for f in LINUX.TTP VMLINUX.BIN INSTALL.CPI ROOT.TGZ; do
      MTOOLS_NO_VFAT=1 mtype -i "$fimg@@512" "::/STLX/$f" 2>/dev/null | cmp -s - "$dir/boot/$f" || same=
    done
    if cmp -s "$dir/folder-cfg.got" "$dir/folder-cfg.want" && [ -n "$same" ]; then
      scenario_folder_boot > "$dir/folder-boot.drive"
      if STLX_DRIVE=$dir/folder-boot.drive "$boot" -I "$fimg" -C -Q -K "$drive" -s "$dir/folder-boot.png" -n 60000 \
           -l "$dir/folder-boot.log" > "$dir/folder-boot.out" 2>&1 &&
         grep -q "command line: root=/dev/acsi0p2 rw rdinit=/none init=/init stlxdir=/STLX" "$dir/folder-boot.log" &&
         driven_to_end "$dir/folder-boot.log" && has "$dir/folder-marker.png" "onto acsi0p2"; then
        ok=1
      fi
    else
      echo "   LINUX.CFG or another file differs from what was expected (folder-cfg.got / .want)" >&2
    fi
  fi
  if [ -n "$ok" ]; then
    verdict folder "passed (installed via INSTALL.CFG, ROOT.TGZ found in \\STLX via stlxdir, LINUX.CFG and NETLINUX.CFG corrected byte-exact, booted through it)"
  else
    verdict folder "FAILED (see $dir/folder.log, $dir/folder-boot.log)"; code=11
  fi
fi

echo "== results:"; cat "$dir/results.txt"
exit $code
