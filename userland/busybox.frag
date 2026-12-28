# BusyBox 1.36.1 configuration for the Atari ST root, applied by
# tools/busybox-build.sh on top of "allnoconfig" (KCONFIG_ALLCONFIG), so
# every applet below is a deliberate line and nothing is on by default.
#
# Why this set: project/workflow/completed/20261204_busybox_userland.md, decision 1.
# hush is the only shell BusyBox offers without an MMU (SH_IS_ASH depends on
# !NOMMU). The applets are the "look around" set plus the editing tools the
# maintainer asked for (grep, head, tail, more, vi). Every byte of text is
# paid once per running process on an ext2 root (the kernel copies a flat
# binary's text per exec, mm/nommu.c do_mmap_private), and once in RAM on
# the initramfs root, so nothing is here for completeness.

# Build
CONFIG_STATIC=y
CONFIG_NOMMU=y
CONFIG_LFS=y
CONFIG_NO_DEBUG_LIB=y
# uClibc-ng without threads (tools/uclibc-build.sh): their tables would be
# in every process's one contiguous data block
CONFIG_SYSROOT="/sysroot"
CONFIG_EXTRA_CFLAGS="-m68000 -msep-data -fno-common"
# elf2flt for a bFLT; -move-rodata keeps the text relocation-free so the kernel
# may map it in place (no Load-to-Ram); the -u list is the libgcc division
# helpers pulled in together (project/lessons.md, "Link 68000 user programs")
CONFIG_EXTRA_LDFLAGS="-Wl,-elf2flt -Wl,-move-rodata -Wl,-u,__mulsi3,-u,__divsi3,-u,__udivsi3,-u,__modsi3,-u,__umodsi3"
CONFIG_INSTALL_APPLET_SYMLINKS=y
CONFIG_PREFIX="./_install"

# Library tuning: buffers from malloc rather than bss (a flat binary's bss is
# part of its one contiguous data block), 4 KB copy buffer, no Unicode, no
# suid handling (no CONFIG_MULTIUSER in the kernel either)
CONFIG_FEATURE_BUFFERS_USE_MALLOC=y
CONFIG_FEATURE_COPYBUF_KB=4
CONFIG_MONOTONIC_SYSCALL=y
CONFIG_SHOW_USAGE=y
CONFIG_BUSYBOX=y
# the shell re-executes itself through this path for pipelines, subshells
# and NOEXEC applets; /proc must be mounted first (inittab does)
CONFIG_BUSYBOX_EXEC_PATH="/proc/self/exe"

# The shell
CONFIG_SHELL_HUSH=y
CONFIG_HUSH=y
CONFIG_SH_IS_HUSH=y
CONFIG_BASH_IS_NONE=y
CONFIG_HUSH_INTERACTIVE=y
CONFIG_HUSH_IF=y
CONFIG_HUSH_LOOPS=y
CONFIG_HUSH_CASE=y
CONFIG_HUSH_TICK=y
CONFIG_HUSH_ECHO=y
CONFIG_HUSH_PRINTF=y
CONFIG_HUSH_TEST=y
CONFIG_HUSH_EXPORT=y
CONFIG_HUSH_SET=y
CONFIG_HUSH_UNSET=y
CONFIG_HUSH_KILL=y
CONFIG_HUSH_WAIT=y
CONFIG_HUSH_COMMAND=y
CONFIG_HUSH_TYPE=y
# functions: /etc/profile defines shutdown over poweroff and reboot
CONFIG_HUSH_FUNCTIONS=y
CONFIG_HUSH_UMASK=y
CONFIG_FEATURE_SH_MATH=y
# NOFORK applets (free, echo, pwd, sync) run inside the shell; everything
# else is found as an applet without a PATH search
CONFIG_FEATURE_SH_NOFORK=y
CONFIG_FEATURE_SH_STANDALONE=y
# line editing: Tab completes commands and paths, the arrows move in the line
# and through the last 15 lines (kept in memory only). It costs 5.7 KB of text
# and 176 bytes per process; the 32 KB block still fits
CONFIG_FEATURE_EDITING=y
CONFIG_FEATURE_EDITING_MAX_LEN=256
CONFIG_FEATURE_EDITING_HISTORY=15
CONFIG_FEATURE_TAB_COMPLETION=y

# Init (used on the initramfs root; the ext2 root has its own tiny init)
CONFIG_INIT=y
CONFIG_FEATURE_USE_INITTAB=y
CONFIG_FEATURE_INIT_SCTTY=y
CONFIG_FEATURE_INIT_QUIET=y
CONFIG_FEATURE_KILL_DELAY=0
CONFIG_INIT_TERMINAL_TYPE="linux"
CONFIG_HALT=y
CONFIG_POWEROFF=y
CONFIG_REBOOT=y

# Looking around
CONFIG_LS=y
CONFIG_FEATURE_LS_FILETYPES=y
CONFIG_FEATURE_LS_SORTFILES=y
CONFIG_FEATURE_LS_TIMESTAMPS=y
CONFIG_FEATURE_LS_USERNAME=y
CONFIG_FEATURE_LS_WIDTH=y
CONFIG_CAT=y
CONFIG_ECHO=y
CONFIG_PWD=y
CONFIG_UNAME=y
CONFIG_UNAME_OSNAME="GNU/Linux"
CONFIG_MOUNT=y
CONFIG_FEATURE_MOUNT_FLAGS=y
CONFIG_UMOUNT=y
CONFIG_DF=y
CONFIG_FREE=y
CONFIG_UPTIME=y
CONFIG_DMESG=y
CONFIG_FEATURE_DMESG_PRETTY=y
CONFIG_PS=y
CONFIG_SYNC=y

# Reading and editing
CONFIG_GREP=y
CONFIG_EGREP=y
CONFIG_FGREP=y
CONFIG_HEAD=y
CONFIG_TAIL=y
CONFIG_MORE=y
CONFIG_VI=y
# The first Mega STE session asked for these (the shell usability item):
# mkdir, rmdir and touch are NOFORK (run inside hush, no process), the
# others NOEXEC (a vfork, no exec and no text copy)
CONFIG_MKDIR=y
CONFIG_RMDIR=y
CONFIG_TOUCH=y
CONFIG_RM=y
CONFIG_CP=y
CONFIG_MV=y
CONFIG_LN=y
CONFIG_CHMOD=y
# top: repaints the whole screen, the slow path here, so a long -d is the
# way to use it; -b -n 1 for one shot, -m for the memory view
CONFIG_TOP=y
CONFIG_FEATURE_TOP_INTERACTIVE=y
CONFIG_FEATURE_TOP_CPU_USAGE_PERCENTAGE=y
CONFIG_FEATURE_TOPMEM=y
CONFIG_FEATURE_VI_MAX_LEN=256
CONFIG_FEATURE_VI_COLON=y
CONFIG_FEATURE_VI_YANKMARK=y
CONFIG_FEATURE_VI_SEARCH=y
CONFIG_FEATURE_VI_USE_SIGNALS=y
CONFIG_FEATURE_VI_WIN_RESIZE=y

# The serial login (the MFP serial tty item): getty on ttyS0 when the kernel
# line says getty=ttyS0 (userland/stlxinit.c), login against /etc/passwd
# (root without a password; the kernel has MULTIUSER for login's setuid),
# and stty for the line. BusyBox's own crypt, so nothing needs libcrypt.
CONFIG_GETTY=y
CONFIG_LOGIN=y
CONFIG_STTY=y
CONFIG_USE_BB_CRYPT=y

# Networking over SLIP (the slip_networking item): clients only, nothing
# listens. userland/slipup.c brings sl0 up and holds the line, instead of
# slattach, ifconfig and route: a resident slattach would be another copy of
# BusyBox's text. ifconfig is here to look at the interface.
CONFIG_PING=y
CONFIG_FEATURE_FANCY_PING=y
CONFIG_NC=y
CONFIG_TELNET=y
CONFIG_IFCONFIG=y
CONFIG_FEATURE_IFCONFIG_STATUS=y
