// SPDX-License-Identifier: GPL-2.0
/*
 * stlxinit: the init of the ext2 root variant, which puts the BusyBox shell
 * on the ST screen without a resident BusyBox init.
 *
 * On this no-MMU kernel a flat binary's text is copied into RAM once per
 * running process when it comes from ext2 (mm/nommu.c, do_mmap_private), so
 * BusyBox init as PID 1 would keep a third copy of BusyBox's text resident
 * next to the shell and its child. This program does what the inittab of
 * the initramfs variant does, in one small process: mount /proc (hush
 * re-executes itself through /proc/self/exe for pipelines and applets),
 * report the time since boot on /dev/console (the NatFeats log in Hatari,
 * the screen on a real machine), then start /bin/sh on /dev/tty0 as a login
 * shell in its own session, and start it again whenever it exits. SIGUSR2,
 * SIGTERM and SIGUSR1, which BusyBox's poweroff, reboot and halt send to
 * PID 1, sync, remount the root read-only and act accordingly.
 *
 * Every line it writes starts with "stlx init:" for tools/shell-test.sh.
 * Built as a bFLT binary with uClibc-ng by tools/userbuild.sh.
 *
 * See project/workflow/completed/20261204_busybox_userland.md, adversarial 1.
 */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/klog.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/wait.h>
#include <unistd.h>

static int con = 1;

static void say(const char *a, const char *b)
{
	write(con, "stlx init: ", 11);
	write(con, a, strlen(a));
	if (b)
		write(con, b, strlen(b));
	write(con, "\n", 1);
}

static const char *num(int v)
{
	static char buf[12];
	char *p = buf + sizeof(buf) - 1;
	int neg = v < 0;

	*p = '\0';
	if (neg)
		v = -v;
	do {
		*--p = '0' + v % 10;
		v /= 10;
	} while (v);
	if (neg)
		*--p = '-';
	return p;
}

static void report_uptime(void)
{
	char buf[64];
	int fd = open("/proc/uptime", O_RDONLY), n;

	if (fd < 0)
		return;
	n = read(fd, buf, sizeof(buf) - 1);
	close(fd);
	if (n <= 0)
		return;
	buf[n] = '\0';
	buf[strcspn(buf, " \n")] = '\0';
	say("uptime at init ", buf);
	say("shell on /dev/tty0", NULL);
}

static void shutdown(int sig)
{
	int how = sig == SIGTERM ? RB_AUTOBOOT : sig == SIGUSR1 ? RB_HALT_SYSTEM : RB_POWER_OFF;

	say(how == RB_AUTOBOOT ? "rebooting" : "powering off", NULL);
	kill(-1, SIGTERM);
	sync();
	mount(NULL, "/", NULL, MS_REMOUNT | MS_RDONLY, NULL);
	reboot(how);
	for (;;)
		pause();
}

static void spawn_shell(void)
{
	static char *const argv[] = { (char *)"-sh", NULL };
	static char *const envp[] = { (char *)"HOME=/root", (char *)"PATH=/bin:/sbin:/usr/bin",
				      (char *)"TERM=linux", NULL };
	int status = 0;
	pid_t pid = vfork();

	if (pid < 0) {
		say("vfork: ", strerror(errno));
		return;
	}
	if (pid == 0) {
		int fd;

		setsid();
		fd = open("/dev/tty0", O_RDWR);
		if (fd < 0)
			_exit(111);
		ioctl(fd, TIOCSCTTY, 0);
		dup2(fd, 0);
		dup2(fd, 1);
		dup2(fd, 2);
		if (fd > 2)
			close(fd);
		execve("/bin/sh", argv, envp);
		_exit(errno == ENOMEM ? 112 : 113);
	}
	while (waitpid(pid, &status, 0) < 0 && errno == EINTR)
		;
	if (WIFEXITED(status) && WEXITSTATUS(status) >= 111)
		say(WEXITSTATUS(status) == 111 ? "cannot open /dev/tty0" :
		    WEXITSTATUS(status) == 112 ? "exec /bin/sh: out of memory" : "exec /bin/sh failed", NULL);
	else
		say("shell exited with status ", num(WIFEXITED(status) ? WEXITSTATUS(status) : -WTERMSIG(status)));
}

int main(void)
{
	struct sigaction sa = { .sa_handler = shutdown };
	int fd;

	fd = open("/dev/console", O_WRONLY);
	if (fd >= 0)
		con = fd;
	if (mount("proc", "/proc", "proc", 0, NULL) < 0 && errno != EBUSY)
		say("mount /proc: ", strerror(errno));
	/*
	 * Kernel messages below KERN_ERR stay off the screen from here on, as
	 * BusyBox's "dmesg -n 4" does in the initramfs variant's inittab: a
	 * printk drawn on the console while a key arrives loses an ACIA byte
	 * (the console item's known limit), and the first such message,
	 * "random: crng init done", is fed by the user's first keystrokes.
	 */
	klogctl(8, NULL, 4);
	report_uptime();
	sigaction(SIGUSR2, &sa, NULL);
	sigaction(SIGTERM, &sa, NULL);
	sigaction(SIGUSR1, &sa, NULL);
	for (;;) {
		spawn_shell();
		say("starting the shell again", NULL);
		sleep(1);
	}
}
