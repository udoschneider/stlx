# The installer's BusyBox: userland/busybox.frag plus the applets the install
# script (tools/mkroot.sh -i) needs, built by tools/busybox-build.sh -f into
# build/busybox-install. A second build rather than a bigger shell, because
# on the ext2 root every byte of text is copied once per running process
# (project/lessons.md, "On no-MMU, a flat binary's text is copied per
# process") and the installer's applets are used once, from the install
# initramfs, where the text is mapped in place anyway.
#
# mkfs.ext2 (BusyBox 1.36.1 writes filetype and dir_index only, which the
# kernel's ext2 reads; no resize_inode; -L for the label), tar and gunzip
# (piped, "gunzip -c ROOT.TGZ | tar -x": tar -z would vfork gunzip through
# BB_EXECVP, which the no-MMU hush cannot do), mkdir and rm for the mount
# points and a redo, sleep for the countdown, hush's read for the answers,
# hush's trap and functions for the error shell.
CONFIG_MKE2FS=y
CONFIG_MKFS_EXT2=y
# cmp: the installer reads LINUX.CFG back after writing the boot line into it
CONFIG_CMP=y
CONFIG_TAR=y
CONFIG_FEATURE_TAR_OLDGNU_COMPATIBILITY=y
CONFIG_FEATURE_TAR_GNU_EXTENSIONS=y
CONFIG_GUNZIP=y
CONFIG_FEATURE_GZIP_DECOMPRESS=y
CONFIG_MKDIR=y
CONFIG_RM=y
CONFIG_SLEEP=y
CONFIG_HUSH_READ=y
CONFIG_HUSH_TRAP=y
CONFIG_HUSH_FUNCTIONS=y
CONFIG_HUSH_LOCAL=y
# Not in the installer: the kernel holds INSTALL.CPI and its unpacked files in
# RAM at the same time, and with the network stack in the kernel the full set
# ran out of memory there (the slip_networking item). An install needs neither
# the network nor a login.
# CONFIG_PING is not set
# CONFIG_FEATURE_FANCY_PING is not set
# CONFIG_NC is not set
# CONFIG_TELNET is not set
# CONFIG_IFCONFIG is not set
# CONFIG_FEATURE_IFCONFIG_STATUS is not set
# CONFIG_GETTY is not set
# CONFIG_LOGIN is not set
# CONFIG_STTY is not set
# CONFIG_USE_BB_CRYPT is not set
# CONFIG_TOP is not set
# CONFIG_FEATURE_TOP_INTERACTIVE is not set
# CONFIG_FEATURE_TOP_CPU_USAGE_PERCENTAGE is not set
# CONFIG_FEATURE_TOPMEM is not set
# the installer asks questions; line editing is for the installed shell
# CONFIG_FEATURE_EDITING is not set
# CONFIG_FEATURE_TAB_COMPLETION is not set
