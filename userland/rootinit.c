// SPDX-License-Identifier: GPL-2.0
/*
 * rootinit: the init that runs from the ACSI root partition.
 *
 * It checks what the ACSI item needs checked and powers off: it prints
 * MemFree (the footprint after init), writes a marker file on its first run
 * and reports it on the next (the "file written is present after a reboot"
 * criterion), reads 1 MB sequentially from the raw root partition and
 * prints the throughput, then syncs, remounts the root read-only so ext2 is
 * left clean, and powers the machine off, which Hatari honours through
 * NatFeats. Every line starts with "stlx rootinit:" so the
 * boot script can grep for it.
 *
 * With "slipup=1" on the kernel command line it runs /bin/slipup before the
 * memory report, so that the numbers include sl0 (tools/slip-test.sh).
 *
 * Built with the uClinux toolchain and uClibc-ng as a bFLT binary
 * (tools/userbuild.sh). No libc stdio beyond snprintf: the output goes
 * through write(1), which the kernel pointed at /dev/console.
 */
#include <errno.h>
#include <stdarg.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define MARKER		"/stlx-marker"
#define MARKER_TEXT	"written by stlx rootinit on the first boot\n"
#define ACSI_MAJOR	28
#define ACSI_MINORS	16
#define READ_OFFSET	(4u << 20)	/* past everything ext2 touched at boot: a cold read */
#define READ_TOTAL	(1u << 20)
#define CHUNK		(64u << 10)

static char chunk[CHUNK];

static void say(const char *fmt, ...)
{
	char line[256];
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vsnprintf(line, sizeof(line) - 1, fmt, ap);
	va_end(ap);
	if (n < 0)
		return;
	if (n > (int)sizeof(line) - 2)
		n = sizeof(line) - 2;
	line[n++] = '\n';
	write(1, "stlx rootinit: ", 15);
	write(1, line, n);
}

static int read_file(const char *path, char *buf, size_t size)
{
	int fd = open(path, O_RDONLY), n;

	if (fd < 0)
		return -1;
	n = read(fd, buf, size - 1);
	close(fd);
	if (n < 0)
		return -1;
	buf[n] = '\0';
	return n;
}

/* "root=/dev/acsi0p2" on the kernel command line -> the device name and its minor */
static int root_device(char *name, size_t size, int *minor)
{
	char cmdline[512], *p, *e;
	unsigned int target, part;

	if (read_file("/proc/cmdline", cmdline, sizeof(cmdline)) < 0)
		return -1;
	p = strstr(cmdline, "root=/dev/");
	if (!p)
		return -1;
	p += 10;
	e = p + strcspn(p, " \n");
	if ((size_t)(e - p) >= size)
		return -1;
	memcpy(name, p, e - p);
	name[e - p] = '\0';
	if (sscanf(name, "acsi%up%u", &target, &part) != 2)
		return -1;
	*minor = target * ACSI_MINORS + part;
	return 0;
}

static void report_memory(void)
{
	char buf[1024], *p;

	if (read_file("/proc/meminfo", buf, sizeof(buf)) < 0) {
		say("/proc/meminfo not readable");
		return;
	}
	for (p = buf; *p; p = strchr(p, '\n') ? strchr(p, '\n') + 1 : p + strlen(p)) {
		if (!strncmp(p, "MemTotal:", 9) || !strncmp(p, "MemFree:", 8) ||
		    !strncmp(p, "MemAvailable:", 13) || !strncmp(p, "Buffers:", 8) ||
		    !strncmp(p, "Cached:", 7) || !strncmp(p, "Slab:", 5)) {
			char *nl = strchr(p, '\n');

			if (nl)
				*nl = '\0';
			say("%s", p);
			if (nl)
				*nl = '\n';
		}
	}
}

static void bring_up_slip(void)
{
	static char *const argv[] = { (char *)"slipup", NULL };
	int status = -1;
	pid_t pid = vfork();

	if (pid == 0) {
		execv("/bin/slipup", argv);
		_exit(127);
	}
	if (pid > 0)
		waitpid(pid, &status, 0);
	say("slipup exit status %d", WIFEXITED(status) ? WEXITSTATUS(status) : -1);
}

static void check_marker(void)
{
	char buf[128];
	int fd, n;

	n = read_file(MARKER, buf, sizeof(buf));
	if (n >= 0) {
		if (n && buf[n - 1] == '\n')
			buf[n - 1] = '\0';
		say("marker found: %s", buf);
		return;
	}
	fd = open(MARKER, O_WRONLY | O_CREAT | O_EXCL, 0644);
	if (fd < 0) {
		say("marker cannot be created: %s", strerror(errno));
		return;
	}
	if (write(fd, MARKER_TEXT, sizeof(MARKER_TEXT) - 1) != (int)sizeof(MARKER_TEXT) - 1)
		say("marker short write: %s", strerror(errno));
	fsync(fd);
	close(fd);
	say("marker written");
}

static long ms_since(const struct timespec *t0)
{
	struct timespec t1;

	clock_gettime(CLOCK_MONOTONIC, &t1);
	return (t1.tv_sec - t0->tv_sec) * 1000 + (t1.tv_nsec - t0->tv_nsec) / 1000000;
}

/* the kernel's view of where time went: user, nice, system, idle, iowait ... in ticks */
static void cpu_times(const char *when)
{
	char buf[256], *nl;

	if (read_file("/proc/stat", buf, sizeof(buf)) < 0)
		return;
	nl = strchr(buf, '\n');
	if (nl)
		*nl = '\0';
	say("%s the read: %s", when, buf);
}

static void sequential_read(void)
{
	char name[32], path[48];
	struct timespec t0;
	unsigned int done = 0;
	int minor, fd, n;
	long ms;

	if (root_device(name, sizeof(name), &minor) < 0) {
		say("no root=/dev/acsi<t>p<n> on the command line, read test skipped");
		return;
	}
	snprintf(path, sizeof(path), "/dev/%s", name);
	if (mknod(path, S_IFBLK | 0600, makedev(ACSI_MAJOR, minor)) < 0 && errno != EEXIST) {
		say("mknod %s: %s", path, strerror(errno));
		return;
	}
	fd = open(path, O_RDONLY);
	if (fd < 0) {
		say("open %s: %s", path, strerror(errno));
		return;
	}
	if (lseek(fd, READ_OFFSET, SEEK_SET) < 0) {
		say("lseek %s: %s", path, strerror(errno));
		close(fd);
		return;
	}
	cpu_times("before");
	clock_gettime(CLOCK_MONOTONIC, &t0);
	while (done < READ_TOTAL) {
		n = read(fd, chunk, CHUNK);
		if (n <= 0) {
			say("read %s at %u: %s", path, READ_OFFSET + done,
			    n ? strerror(errno) : "end of device");
			close(fd);
			return;
		}
		done += n;
	}
	ms = ms_since(&t0);
	cpu_times("after");
	close(fd);
	say("read %u bytes from %s at offset %u in %ld ms: %ld KB/s", done, path,
	    READ_OFFSET, ms, ms ? (long)(done / 1024) * 1000 / ms : -1);
}

int main(void)
{
	say("hello from the ACSI root partition");
	if (mount("proc", "/proc", "proc", 0, NULL) < 0 && errno != EBUSY)
		say("mount /proc: %s", strerror(errno));
	if (getenv("slipup"))
		bring_up_slip();
	report_memory();
	check_marker();
	sequential_read();
	sync();
	/* leave the filesystem clean: ext2 marks itself valid on a read-only remount */
	if (mount(NULL, "/", NULL, MS_REMOUNT | MS_RDONLY, NULL) < 0)
		say("remount read-only: %s", strerror(errno));
	say("done, powering off");
	reboot(RB_POWER_OFF);
	for (;;)
		pause();
}
