// SPDX-License-Identifier: GPL-2.0
/*
 * stlxinit: the init of the ext2 root variant, which puts the BusyBox shell
 * on the ST screen without a resident BusyBox init.
 *
 * This program does what the inittab of the initramfs variant does, in one
 * small process: mount /proc (hush
 * re-executes itself through /proc/self/exe for pipelines and applets),
 * report the time since boot on /dev/console (the NatFeats log in Hatari,
 * the screen on a real machine), then start /bin/sh on /dev/tty1 as a login
 * shell in its own session, and start it again whenever it exits. SIGUSR2,
 * SIGTERM and SIGUSR1, which BusyBox's poweroff, reboot and halt send to
 * PID 1, sync, remount the root read-only and act accordingly.
 *
 * It also keeps BusyBox's text mapped (hold_text). On an ext2 root the first
 * process that runs BusyBox loads its text into one contiguous block, 268 KB
 * out of a free block of 512 KB, and the others share it (mm/nommu.c,
 * do_mmap). When the last shell exited, the text went with it, no such block
 * was left, and no shell could start again.
 *
 * Two more virtual terminals, tty2 and tty3 (Alt+F2, Alt+F3 on the ST
 * keyboard; Alt+F1 returns), each get a shell the first time the console is
 * switched to them, not before: a shell costs its data block and heap
 * whether anyone looks at it or not. The waiting is done
 * by a child running this same program as "stlxinit -w N" (vfork cannot
 * block before exec), which opens /dev/ttyN and sleeps in VT_WAITACTIVE
 * until that terminal is shown, then exits; this process then starts the
 * shell there, and starts a waiter again when that shell exits.
 *
 * With "getty=ttyS0" on the kernel command line (the kernel hands init a
 * word it does not know as an environment variable) it also runs BusyBox's
 * getty on the modem port at 19200 baud, which hands over to login, and
 * starts it again when the session ends. Off by default: SLIP
 * needs the port.
 *
 * Every line it writes starts with "stlx init:" for tools/shell-test.sh.
 * Built as a bFLT binary with uClibc-ng by tools/userbuild.sh.
 *
 * See project/workflow/completed/20261204_busybox_userland.md, adversarial 1.
 */
#include <errno.h>
#include <stdlib.h>
#include <fcntl.h>
#include <signal.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/klog.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/wait.h>
#include <unistd.h>
#include <linux/vt.h>

static int con = 1;

/* the terminals: the first always has a shell, the others when first shown */
struct term {
	const char *dev;
	int vt;
	pid_t pid;
	int shell;		/* what pid is: 1 a shell, 0 a waiter */
	int off;		/* given up (no node, no VT_WAITACTIVE) */
	const char *getty;	/* a getty on this port (vt 0), not a shell */
};
static struct term terms[] = {
	{ .dev = "/dev/tty1", .vt = 1 }, { .dev = "/dev/tty2", .vt = 2 }, { .dev = "/dev/tty3", .vt = 3 },
	{ .vt = 0, .off = 1 },	/* the serial line, when getty= names it */
};
#define NTERMS ((int)(sizeof(terms) / sizeof(terms[0])))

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
}

/*
 * Map BusyBox's text as binfmt_flat does, from the start of the file to its
 * data (the header's fourth word), and never let go: mm/nommu.c gives every
 * mapping of it the same memory. Without it the first shell still starts.
 */
static void hold_text(void)
{
	unsigned long h[4];	/* "bFLT", version, entry, data start */
	int fd = open("/bin/busybox", O_RDONLY | O_CLOEXEC);

	if (fd < 0 || read(fd, h, sizeof(h)) != sizeof(h) ||
	    mmap(NULL, h[3], PROT_READ | PROT_EXEC, MAP_PRIVATE, fd, 0) == MAP_FAILED)
		say("cannot keep /bin/busybox loaded: ", strerror(errno));
	if (fd >= 0)
		close(fd);	/* the mapping keeps the file */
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

/*
 * Start a shell on t, or (waiter) a copy of this program that waits for
 * t's terminal to be shown. The child's exit status tells what went wrong:
 * 111 cannot open the device, 112 exec out of memory, 113 exec failed,
 * 114 VT_WAITACTIVE failed; a waiter exits 0 when its terminal is shown.
 */
static void start(struct term *t, int waiter)
{
	static char *const sh_argv[] = { (char *)"-sh", NULL };
	static char vt_num[2];
	static char *const wait_argv[] = { (char *)"stlxinit", (char *)"-w", vt_num, NULL };
	static char *const envp[] = { (char *)"HOME=/root", (char *)"PATH=/bin:/sbin:/usr/bin",
				      (char *)"TERM=linux", NULL };
	static char *getty_argv[] = { (char *)"getty", (char *)"-L", (char *)"19200", NULL,
				      (char *)"vt100", NULL };
	pid_t pid;

	vt_num[0] = '0' + t->vt;
	if (t->getty) {
		/* getty opens the line and makes the session itself */
		getty_argv[3] = (char *)t->getty;
		pid = vfork();
		if (pid == 0) {
			execve("/sbin/getty", getty_argv, envp);
			_exit(errno == ENOMEM ? 112 : 113);
		}
		t->pid = pid < 0 ? 0 : pid;
		t->shell = 1;
		if (pid > 0)
			say("getty on ", t->dev);
		return;
	}
	vt_num[1] = '\0';
	pid = vfork();
	if (pid < 0) {
		say("vfork: ", strerror(errno));
		t->pid = 0;
		return;
	}
	if (pid == 0) {
		int fd;

		if (!waiter)
			setsid();
		fd = open(t->dev, O_RDWR);
		if (fd < 0)
			_exit(111);
		if (!waiter)
			ioctl(fd, TIOCSCTTY, 0);
		dup2(fd, 0);
		dup2(fd, 1);
		dup2(fd, 2);
		if (fd > 2)
			close(fd);
		if (waiter)
			execve("/init", wait_argv, envp);
		else
			execve("/bin/sh", sh_argv, envp);
		_exit(errno == ENOMEM ? 112 : 113);
	}
	t->pid = pid;
	t->shell = !waiter;
	if (!waiter)
		say("shell on ", t->dev);
}

/* a child has ended: what it was decides what starts next on its terminal */
static void ended(struct term *t, int status)
{
	int code = WIFEXITED(status) ? WEXITSTATUS(status) : -1;

	t->pid = 0;
	if (t->getty) {
		if (code == 112 || code == 113) {
			say(code == 112 ? "exec /sbin/getty: out of memory for " :
			    "exec /sbin/getty failed for ", t->dev);
			t->off = 1;
			return;
		}
		sleep(1);	/* a line that hangs up at once must not spin */
		start(t, 0);
		return;
	}
	if (t->shell) {
		if (code == 111 || code == 112 || code == 113)
			say(code == 111 ? "cannot open " : code == 112 ? "exec /bin/sh: out of memory on " :
			    "exec /bin/sh failed on ", t->dev);
		else
			say("shell exited with status ", num(code >= 0 ? code : -WTERMSIG(status)));
		if (t->vt == 1) {
			say("starting the shell again", NULL);
			sleep(1);
			start(t, 0);
		} else {
			start(t, 1);	/* a shell again when the terminal is next shown */
		}
	} else if (code == 0) {
		start(t, 0);		/* the terminal was shown: its shell */
	} else {
		say(code == 111 ? "no node for " : "no virtual terminal switching for ", t->dev);
		t->off = 1;
	}
}

int main(int argc, char **argv)
{
	struct sigaction sa = { .sa_handler = shutdown };
	int fd, i;

	/* "stlxinit -w N": the waiter, fd 0 is /dev/ttyN (see start) */
	if (argc == 3 && strcmp(argv[1], "-w") == 0) {
		if (ioctl(0, VT_WAITACTIVE, argv[2][0] - '0') < 0)
			_exit(114);
		_exit(0);
	}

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
	hold_text();
	start(&terms[0], 0);
	for (i = 1; i < NTERMS - 1; i++)
		start(&terms[i], 1);
	{
		/* getty=ttyS0: the device's name without /dev/ */
		static char dev[32] = "/dev/";
		struct term *t = &terms[NTERMS - 1];
		const char *g = getenv("getty");

		if (g && *g && !strchr(g, '/') && strlen(g) < sizeof(dev) - 5) {
			strcpy(dev + 5, g);
			t->dev = dev;
			t->getty = g;
			t->off = 0;
			start(t, 0);
		}
	}
	for (;;) {
		int status;
		pid_t pid = waitpid(-1, &status, 0);

		if (pid < 0) {
			if (errno == ECHILD) {
				/* nothing running at all: the first shell at least */
				sleep(1);
				start(&terms[0], 0);
			}
			continue;
		}
		for (i = 0; i < NTERMS; i++)
			if (terms[i].pid == pid)
				ended(&terms[i], status);
	}
}
