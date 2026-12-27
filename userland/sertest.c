// SPDX-License-Identifier: GPL-2.0
/*
 * sertest: the ST side of the serial transfer check (tools/serial-xfer.py
 * is the host side). Opens the modem port raw, announces itself, receives
 * N bytes and reports their CRC-32, sends a file and reports its CRC-32,
 * and prints the port's error counters (TIOCGICOUNT) before and after.
 *
 *   sertest [-d DEV] [-b BAUD] [-c] [-r N] [-s FILE] [-t SECONDS]
 *     -d  the port (default /dev/ttyS0)       -b  baud rate (default 19200)
 *     -c  RTS/CTS flow control (CRTSCTS)      -r  receive N bytes (default 65536)
 *     -s  send FILE after receiving (default /RAND.BIN when it exists)
 *     -t  give up receiving after SECONDS without a byte (default 10)
 *
 * The wire protocol, line-based around the raw data: the ST writes
 * "STLX-READY <n>\n" and the host sends n bytes; then the ST writes
 * "STLX-DATA <n>\n" and n bytes. Every report line starts with
 * "stlx sertest:" for the Hatari log and the ST screen alike.
 *
 * As PID 1 (the Hatari run of tools/serial-test.sh) it creates /dev/ttyS0
 * if the root has none, runs with the defaults and powers off.
 */
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <linux/serial.h>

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
	write(1, "stlx sertest: ", 14);
	write(1, line, n);
}

static unsigned long crc_table[256];

static void crc_init(void)
{
	unsigned long c;
	int i, k;

	for (i = 0; i < 256; i++) {
		c = i;
		for (k = 0; k < 8; k++)
			c = c & 1 ? 0xedb88320UL ^ (c >> 1) : c >> 1;
		crc_table[i] = c;
	}
}

static unsigned long crc32(unsigned long crc, const unsigned char *p, size_t n)
{
	crc ^= 0xffffffffUL;
	while (n--)
		crc = crc_table[(crc ^ *p++) & 0xff] ^ (crc >> 8);
	return crc ^ 0xffffffffUL;
}

static long ms_since(const struct timespec *t0)
{
	struct timespec t;

	clock_gettime(CLOCK_MONOTONIC, &t);
	return (t.tv_sec - t0->tv_sec) * 1000 + (t.tv_nsec - t0->tv_nsec) / 1000000;
}

static speed_t speed_of(long baud)
{
	switch (baud) {
	case 50: return B50;
	case 75: return B75;
	case 110: return B110;
	case 134: return B134;
	case 150: return B150;
	case 200: return B200;
	case 300: return B300;
	case 600: return B600;
	case 1200: return B1200;
	case 1800: return B1800;
	case 2400: return B2400;
	case 4800: return B4800;
	case 9600: return B9600;
	case 19200: return B19200;
	case 38400: return B38400;
	}
	return 0;
}

static int write_all(int fd, const void *buf, size_t n)
{
	const char *p = buf;

	while (n) {
		ssize_t w = write(fd, p, n);

		if (w < 0) {
			if (errno == EINTR)
				continue;
			return -1;
		}
		p += w;
		n -= w;
	}
	return 0;
}

static void counters(int fd, const char *when, struct serial_icounter_struct *ic)
{
	memset(ic, 0, sizeof(*ic));
	if (ioctl(fd, TIOCGICOUNT, ic) < 0) {
		say("TIOCGICOUNT: %s", strerror(errno));
		return;
	}
	say("counters %s: rx %d tx %d frame %d parity %d overrun %d brk %d buf_overrun %d cts %d",
	    when, ic->rx, ic->tx, ic->frame, ic->parity, ic->overrun, ic->brk,
	    ic->buf_overrun, ic->cts);
}

/* the port's line of /proc/tty/driver/atarist_mfp: the same counters, as serial_core shows them */
static void proc_line(void)
{
	char text[512], *p, *nl;
	int fd = open("/proc/tty/driver/atarist_mfp", O_RDONLY), n;

	if (fd < 0) {
		say("/proc/tty/driver/atarist_mfp: %s", strerror(errno));
		return;
	}
	n = read(fd, text, sizeof(text) - 1);
	close(fd);
	if (n <= 0)
		return;
	text[n] = 0;
	for (p = text; p && *p; p = nl ? nl + 1 : NULL) {
		nl = strchr(p, '\n');
		if (nl)
			*nl = 0;
		say("proc: %s", p);
	}
}

static unsigned char buf[4096];

int main(int argc, char **argv)
{
	const char *dev = "/dev/ttyS0", *sendfile = NULL;
	long baud = 19200, want = 65536, idle_s = 10;
	int crtscts = 0, fd, opt, pid1 = getpid() == 1;
	struct serial_icounter_struct before, after;
	struct termios tio;
	struct timespec t0;
	unsigned long crc = 0;
	long got = 0, idle = 0, ms;
	char line[64];
	speed_t speed;

	while ((opt = getopt(argc, argv, "d:b:cr:s:t:")) != -1) {
		switch (opt) {
		case 'd': dev = optarg; break;
		case 'b': baud = atol(optarg); break;
		case 'c': crtscts = 1; break;
		case 'r': want = atol(optarg); break;
		case 's': sendfile = optarg; break;
		case 't': idle_s = atol(optarg); break;
		default:
			say("usage: sertest [-d DEV] [-b BAUD] [-c] [-r N] [-s FILE] [-t SECONDS]");
			return 2;
		}
	}
	if (!sendfile && access("/RAND.BIN", R_OK) == 0)
		sendfile = "/RAND.BIN";
	speed = speed_of(baud);
	if (!speed) {
		say("baud rate %ld not supported", baud);
		return 2;
	}
	crc_init();

	if (pid1) {
		if (access(dev, F_OK) < 0 && !strcmp(dev, "/dev/ttyS0"))
			mknod(dev, S_IFCHR | 0600, makedev(4, 64));
		mount("proc", "/proc", "proc", 0, NULL);
	}
	fd = open(dev, O_RDWR | O_NOCTTY);
	if (fd < 0) {
		say("open %s: %s", dev, strerror(errno));
		goto out;
	}
	if (tcgetattr(fd, &tio) < 0) {
		say("tcgetattr %s: %s", dev, strerror(errno));
		goto out;
	}
	cfmakeraw(&tio);
	tio.c_cflag |= CLOCAL | CREAD;
	if (crtscts)
		tio.c_cflag |= CRTSCTS;
	else
		tio.c_cflag &= ~CRTSCTS;
	tio.c_cc[VMIN] = 0;
	tio.c_cc[VTIME] = 10;		/* reads return after 1 s without a byte */
	cfsetispeed(&tio, speed);
	cfsetospeed(&tio, speed);
	if (tcsetattr(fd, TCSANOW, &tio) < 0) {
		say("tcsetattr %s: %s", dev, strerror(errno));
		goto out;
	}
	tcflush(fd, TCIOFLUSH);
	say("%s at %ld 8N1, %s", dev, baud, crtscts ? "RTS/CTS" : "no flow control");
	counters(fd, "before", &before);

	if (want > 0) {
		snprintf(line, sizeof(line), "STLX-READY %ld\n", want);
		write_all(fd, line, strlen(line));
		clock_gettime(CLOCK_MONOTONIC, &t0);
		while (got < want) {
			long n = want - got;
			ssize_t r = read(fd, buf, n < (long)sizeof(buf) ? n : (long)sizeof(buf));

			if (r < 0 && errno != EINTR) {
				say("read: %s", strerror(errno));
				break;
			}
			if (r <= 0) {
				if (++idle >= idle_s)
					break;
				continue;
			}
			idle = 0;
			crc = crc32(crc, buf, r);
			got += r;
		}
		ms = ms_since(&t0) - (got < want ? idle_s * 1000 : 0);
		say("received %ld of %ld bytes, crc32 %08lx, in %ld ms (%ld bytes/s)%s",
		    got, want, crc, ms, ms > 0 ? got * 1000 / ms : 0,
		    got < want ? ", timed out" : "");
	}

	if (sendfile) {
		int in = open(sendfile, O_RDONLY);
		struct stat st;
		long sent = 0;

		if (in < 0 || fstat(in, &st) < 0) {
			say("open %s: %s", sendfile, strerror(errno));
		} else {
			snprintf(line, sizeof(line), "STLX-DATA %ld\n", (long)st.st_size);
			write_all(fd, line, strlen(line));
			crc = 0;
			clock_gettime(CLOCK_MONOTONIC, &t0);
			for (;;) {
				ssize_t r = read(in, buf, sizeof(buf));

				if (r <= 0)
					break;
				if (write_all(fd, buf, r) < 0) {
					say("write: %s", strerror(errno));
					break;
				}
				crc = crc32(crc, buf, r);
				sent += r;
			}
			tcdrain(fd);
			ms = ms_since(&t0);
			say("sent %ld bytes of %s, crc32 %08lx, in %ld ms (%ld bytes/s)",
			    sent, sendfile, crc, ms, ms > 0 ? sent * 1000 / ms : 0);
			close(in);
		}
	}

	counters(fd, "after", &after);
	say("errors during the run: frame %d parity %d overrun %d brk %d buf_overrun %d",
	    after.frame - before.frame, after.parity - before.parity,
	    after.overrun - before.overrun, after.brk - before.brk,
	    after.buf_overrun - before.buf_overrun);
	proc_line();
	close(fd);
out:
	say("done");
	if (pid1) {
		sync();
		reboot(RB_POWER_OFF);
		for (;;)
			pause();
	}
	return 0;
}
