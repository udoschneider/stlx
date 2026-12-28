// SPDX-License-Identifier: GPL-2.0
/*
 * slipup: bring up sl0, IPv4 over CSLIP on the modem port, in one command.
 *
 * Usage: slipup [-p] [-n] [-d DEV] [-a ADDR] [-g GATEWAY]
 *   -p  plain SLIP instead of CSLIP (VJ header compression, RFC 1144)
 *   -n  no RTS/CTS, for a cable without the handshake lines
 *   -d  the serial port (default /dev/ttyS0), always 19200 8N1
 *   -a  our address (default 10.0.2.15), -g the peer, default route and
 *       (as 10.0.2.3) name server's network (default 10.0.2.2): slirp's
 *       addresses, which tools/slip-host.py uses on the other end
 *
 * It sets the SLIP line discipline, the interface, the default route and lo,
 * then leaves /bin/sliphold behind with the port as its fd 0, because the
 * line discipline lasts only while the port is open. Killing sliphold takes
 * sl0 down. This does the work of slattach, ifconfig and
 * route in one small program: BusyBox's slattach would stay resident
 * with a 32 KB data block.
 *
 * On the kernel without networking it says which loader starts the other one.
 *
 * Every line starts with "stlx slipup:". Exit status 0 when sl0 is up.
 * Built as a bFLT binary by tools/userbuild.sh.
 */
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <net/if.h>
#include <net/route.h>
#include <netinet/in.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <termios.h>
#include <unistd.h>

#define N_SLIP_LDISC	1
#define ENCAP_SLIP	0
#define ENCAP_CSLIP	1
#define SLIP_MTU	296	/* 256 bytes of data: 150 ms a packet at 19200 */

static void say(const char *a, const char *b)
{
	write(1, "stlx slipup: ", 13);
	write(1, a, strlen(a));
	if (b)
		write(1, b, strlen(b));
	write(1, "\n", 1);
}

static int fail(const char *what)
{
	int e = errno;

	say(what, ": failed");
	say("  ", strerror(e));
	return 1;
}

static void set_addr(struct sockaddr *sa, in_addr_t a)
{
	struct sockaddr_in *in = (struct sockaddr_in *)sa;

	memset(in, 0, sizeof(*in));
	in->sin_family = AF_INET;
	in->sin_addr.s_addr = a;
}

static int if_up(int s, const char *name)
{
	struct ifreq ifr;

	memset(&ifr, 0, sizeof(ifr));
	strcpy(ifr.ifr_name, name);
	if (ioctl(s, SIOCGIFFLAGS, &ifr) < 0)
		return -1;
	ifr.ifr_flags |= IFF_UP | IFF_RUNNING;
	return ioctl(s, SIOCSIFFLAGS, &ifr);
}

int main(int argc, char **argv)
{
	static const char *dev = "/dev/ttyS0", *addr = "10.0.2.15", *gw = "10.0.2.2";
	static char *const hold[] = { (char *)"sliphold", NULL };
	int encap = ENCAP_CSLIP, ldisc = N_SLIP_LDISC, rtscts = 1;
	static volatile int failed;
	struct termios tio;
	struct ifreq ifr;
	struct rtentry rt;
	in_addr_t a, g;
	int c, fd, s;
	pid_t pid;

	while ((c = getopt(argc, argv, "pnd:a:g:")) != -1) {
		switch (c) {
		case 'p': encap = ENCAP_SLIP; break;
		case 'n': rtscts = 0; break;
		case 'd': dev = optarg; break;
		case 'a': addr = optarg; break;
		case 'g': gw = optarg; break;
		default:
			say("usage: slipup [-p] [-n] [-d DEV] [-a ADDR] [-g GATEWAY]", NULL);
			return 2;
		}
	}
	a = inet_addr(addr);
	g = inet_addr(gw);
	if (a == INADDR_NONE || g == INADDR_NONE) {
		say("bad address", NULL);
		return 2;
	}

	/* socket() is not there at all without CONFIG_NET */
	s = socket(AF_INET, SOCK_DGRAM, 0);
	if (s < 0 && errno == ENOSYS) {
		say("this kernel has no networking. Start Linux with NETLINUX.TTP", NULL);
		return 1;
	}
	if (s < 0)
		return fail("socket");

	/* the line: raw 19200 8N1; O_NONBLOCK so that open() never waits for DCD */
	fd = open(dev, O_RDWR | O_NOCTTY | O_NONBLOCK);
	if (fd < 0)
		return fail(dev);
	if (tcgetattr(fd, &tio) < 0)
		return fail("tcgetattr");
	cfmakeraw(&tio);
	tio.c_iflag = IGNBRK | IGNPAR;
	tio.c_cflag = CS8 | CREAD | CLOCAL | (rtscts ? CRTSCTS : 0);
	cfsetispeed(&tio, B19200);
	cfsetospeed(&tio, B19200);
	if (tcsetattr(fd, TCSAFLUSH, &tio) < 0)
		return fail("tcsetattr");
	if (ioctl(fd, TIOCSETD, &ldisc) < 0)
		return fail("the SLIP line discipline");
	if (ioctl(fd, SIOCSIFENCAP, &encap) < 0)
		return fail("SLIP encapsulation");
	memset(&ifr, 0, sizeof(ifr));
	if (ioctl(fd, SIOCGIFNAME, ifr.ifr_name) < 0)
		return fail("interface name");

	set_addr(&ifr.ifr_addr, a);
	if (ioctl(s, SIOCSIFADDR, &ifr) < 0)
		return fail("address");
	set_addr(&ifr.ifr_dstaddr, g);
	if (ioctl(s, SIOCSIFDSTADDR, &ifr) < 0)
		return fail("peer address");
	ifr.ifr_mtu = SLIP_MTU;
	if (ioctl(s, SIOCSIFMTU, &ifr) < 0)
		return fail("mtu");
	if (if_up(s, ifr.ifr_name) < 0)
		return fail("interface up");
	if (if_up(s, "lo") < 0)
		say("lo: ", strerror(errno));
	memset(&rt, 0, sizeof(rt));
	set_addr(&rt.rt_dst, INADDR_ANY);
	set_addr(&rt.rt_genmask, INADDR_ANY);
	set_addr(&rt.rt_gateway, g);
	rt.rt_flags = RTF_UP | RTF_GATEWAY;
	if (ioctl(s, SIOCADDRT, &rt) < 0)
		return fail("default route");
	close(s);

	/* the program that keeps the port open */
	pid = vfork();
	if (pid == 0) {
		dup2(fd, 0);
		if (fd > 2)
			close(fd);
		execv("/bin/sliphold", hold);
		failed = errno;		/* vfork: the parent's memory */
		_exit(127);
	}
	if (pid < 0)
		return fail("vfork");
	if (failed) {
		errno = failed;
		return fail("/bin/sliphold");
	}
	say(ifr.ifr_name, encap == ENCAP_CSLIP ? " up, CSLIP at 19200 baud" : " up, SLIP at 19200 baud");
	say("us ", addr);
	say("gateway ", gw);
	return 0;
}
