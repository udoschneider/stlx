// SPDX-License-Identifier: GPL-2.0
/*
 * coninit: the init that proves the framebuffer console and the keyboard.
 *
 * Booted as rdinit=/coninit from a small initrd with "console=tty0
 * console=nfcon", so the kernel log is drawn on the ST screen and /dev/console
 * (the last console= given) is the NatFeats log that tools/fbcon-test.sh
 * reads. It opens /dev/tty0, the virtual console on the screen, prints a
 * prompt to both, reads one line typed on the ST keyboard (the VT echoes the
 * keys onto the screen itself), reports the line on the log, waits for a
 * second line (the test script types it once it has taken its screenshot),
 * and powers off. Every log line starts with "stlx coninit:" for the test
 * to grep; a missing or wrong line is a failed criterion. No line in 60 s
 * of machine time is reported as a timeout and the machine is powered off,
 * so a dead keyboard ends the run instead of hanging Hatari.
 *
 * Built as a bFLT binary with uClibc-ng by tools/userbuild.sh.
 */
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/select.h>
#include <sys/time.h>
#include <termios.h>
#include <unistd.h>

#define LINE_TIMEOUT_S	60

static int tty = -1;

static void say(const char *fmt, ...)
{
	static const char prefix[] = "stlx coninit: ";
	const int plen = sizeof(prefix) - 1;
	char line[200];
	va_list ap;
	int n;

	memcpy(line, prefix, plen);
	va_start(ap, fmt);
	n = vsnprintf(line + plen, sizeof(line) - plen - 1, fmt, ap);
	va_end(ap);
	if (n < 0)
		return;
	n += plen;
	if (n > (int)sizeof(line) - 2)
		n = sizeof(line) - 2;
	line[n++] = '\n';
	/*
	 * One write a line: Hatari logs its own messages into the same file,
	 * and one that lands between two writes splits the line the tests
	 * look for.
	 */
	write(1, line, n);
	if (tty >= 0)
		write(tty, line, n);
}

/* One line from the console, canonical mode: returns the length, -1 on timeout, -2 on error. */
static int read_line(char *buf, size_t size)
{
	struct timeval tv = { LINE_TIMEOUT_S, 0 };
	fd_set fds;
	int n;

	FD_ZERO(&fds);
	FD_SET(tty, &fds);
	n = select(tty + 1, &fds, NULL, NULL, &tv);
	if (n == 0)
		return -1;
	if (n < 0)
		return -2;
	n = read(tty, buf, size - 1);
	if (n < 0)
		return -2;
	while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r'))
		n--;
	buf[n] = '\0';
	return n;
}

static int read_file(const char *path, char *buf, size_t size)
{
	int fd, n;

	fd = open(path, O_RDONLY);
	if (fd < 0)
		return -1;
	n = read(fd, buf, size - 1);
	close(fd);
	if (n < 0)
		return -1;
	buf[n] = '\0';
	return n;
}

/* On a timeout: what the kernel thinks of the interrupts, for the log. */
static void dump_interrupts(void)
{
	char buf[1024];
	int n = read_file("/proc/interrupts", buf, sizeof(buf));

	if (n > 0) {
		say("/proc/interrupts:");
		write(1, buf, n);
	}
}

static void power_off(void)
{
	sync();
	reboot(RB_POWER_OFF);
	for (;;)
		pause();
}

int main(void)
{
	char line[128];
	int n;

	/* seconds since boot, the kernel's clock: the console's cost shows here */
	mount("proc", "/proc", "proc", 0, NULL);
	if (read_file("/proc/uptime", line, sizeof(line)) > 0) {
		char *sp = strchr(line, ' ');

		if (sp)
			*sp = '\0';
		say("uptime at init %s s", line);
	}

	tty = open("/dev/tty0", O_RDWR);
	if (tty < 0) {
		say("cannot open /dev/tty0: %s", strerror(errno));
		power_off();
	}
	say("console test, type a line");

	n = read_line(line, sizeof(line));
	if (n == -1) {
		struct termios t;
		char hex[3 * 64 + 1];
		int i, m;

		say("timeout: no line in %d s", LINE_TIMEOUT_S);
		dump_interrupts();
		/* whatever did arrive, raw, for the log */
		if (tcgetattr(tty, &t) == 0) {
			t.c_lflag &= ~(ICANON | ECHO);
			t.c_cc[VMIN] = 0;
			t.c_cc[VTIME] = 5;
			tcsetattr(tty, TCSANOW, &t);
		}
		m = read(tty, line, 64);
		for (i = 0; i < m; i++)
			snprintf(hex + 3 * i, 4, "%02x ", (unsigned char)line[i]);
		say("pending input: %d bytes%s%s", m, m > 0 ? ": " : "", m > 0 ? hex : "");
	}
	else if (n == -2)
		say("read error on /dev/tty0: %s", strerror(errno));
	else
		say("read \"%s\"", line);

	if (n >= 0) {
		/* the test script types this once the screenshot is taken */
		n = read_line(line, sizeof(line));
		if (n >= 0)
			say("second line \"%s\", powering off", line);
		else
			say("no second line, powering off");
	}
	power_off();
	return 0;
}
