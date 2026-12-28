// SPDX-License-Identifier: GPL-2.0
/*
 * ssh, ssh-keygen: run Dropbear's client or key generator with good random
 * numbers.
 *
 * Usage: ssh [dbclient's options] [user@]host [command]
 *        ssh-keygen [dropbearkey's options]
 *   ssh-keygen without options makes /root/.ssh/id_dropbear, the Ed25519 key
 *   that ssh uses by itself, and prints its public half.
 *
 * One program with two names; the real ones are in /usr/libexec. An ST has no
 * source of randomness when it starts, and an SSH key made from predictable
 * numbers protects nothing. So a seed is kept in /etc/random-seed:
 *   - It is deleted before the kernel is told to count on it, and replaced
 *     at once by a new one, so no seed is ever used twice.
 *   - Without one (first use, or a power cut between the two steps) the
 *     user types some keys, and their times become the seed. No image or
 *     archive may ship a seed: every machine would have the same.
 *   - Each run refills the kernel's pool, so ssh never waits for it.
 *   - On a read-only root the old seed can't be deleted, so it isn't used.
 *
 * The client's code is one block of 128 KB, and after some use of the machine
 * free memory is in smaller pieces. So the first ssh leaves "ssh-hold" behind,
 * this program again, which keeps the code mapped; the kernel shares it with
 * every later dbclient. It holds about 130 KB until it is killed or the
 * machine is shut down.
 *
 * Its own lines start with "stlx ssh:". Exit status: the program's; 1 when no
 * seed could be made; 126 out of memory; 127 it couldn't be started.
 * Built as a bFLT binary by tools/userbuild.sh.
 */
#include <errno.h>
#include <fcntl.h>
#include <linux/random.h>
#include <signal.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#define SEED	"/etc/random-seed"
#define KEYS	64		/* 256 bits: 4 a key, timed to 81 us (Timer C) */
#define CLIENT	"/usr/libexec/dbclient"
#define KEYFILE	"/root/.ssh/id_dropbear"

static void out(const char *s)
{
	write(2, s, strlen(s));
}

static int fail(const char *what)
{
	out("stlx ssh: ");
	out(what);
	out("\n");
	return -1;
}

/* the kernel's pool gets buf and counts it as 256 bits; then a fresh key */
static int credit(int rnd, const void *buf, int len)
{
	static struct {
		int bits, size;
		unsigned char buf[KEYS * sizeof(struct timespec) + KEYS];
	} pool;

	pool.bits = 256;
	pool.size = len;
	memcpy(pool.buf, buf, len);
	if (ioctl(rnd, RNDADDENTROPY, &pool) < 0 || ioctl(rnd, RNDRESEEDCRNG) < 0)
		return fail("the kernel refused the seed");
	return 0;
}

static int type_keys(int rnd)
{
	static struct {
		struct timespec t[KEYS];
		char c[KEYS];
	} k;
	struct termios old, raw;
	int n = 0, bad = 0;
	char c, last = 0;

	if (tcgetattr(0, &old) < 0)
		return fail("no random seed yet: run ssh once at a terminal");
	out("stlx ssh: this machine has no random seed yet. Type any keys, at an\n"
	    "stlx ssh: uneven pace, until the line of dots is full (Ctrl-C ends).\n"
	    "[................................]\r[");
	raw = old;
	raw.c_lflag &= ~(ICANON | ECHO | ISIG);
	raw.c_cc[VMIN] = 1;
	raw.c_cc[VTIME] = 0;
	tcsetattr(0, TCSAFLUSH, &raw);
	while (n < KEYS) {
		if (read(0, &c, 1) != 1 || c == 3) {
			bad = 1;
			break;
		}
		if (c == last)
			continue;	/* a held key repeats by the clock */
		last = c;
		clock_gettime(CLOCK_MONOTONIC, &k.t[n]);
		k.c[n] = c;
		if (n++ & 1)
			out("#");
	}
	out(bad ? "\n" : "\nstlx ssh: thank you, that is enough.\n");
	if (!bad)
		sleep(2);	/* the keys still on their way must not reach the shell */
	tcsetattr(0, TCSAFLUSH, &old);
	if (bad)
		return fail("no seed, stopped");
	return credit(rnd, &k, sizeof(k));
}

static int seed(void)
{
	unsigned char s[32];
	int rnd, fd, n = 0;

	rnd = open("/dev/random", O_RDWR);
	if (rnd < 0)
		return fail("no /dev/random");
	fd = open(SEED, O_RDONLY);
	if (fd >= 0) {
		n = read(fd, s, sizeof(s));
		close(fd);
		if (unlink(SEED) < 0)
			return fail("can't replace " SEED ": is the root read-only?");
		sync();
	}
	if (n == sizeof(s) ? credit(rnd, s, n) : type_keys(rnd))
		return -1;
	close(rnd);
	/* never block here: the pool was just filled */
	if (getrandom(s, sizeof(s), GRND_NONBLOCK) != sizeof(s))
		return fail("no random numbers from the kernel");
	fd = open(SEED, O_WRONLY | O_CREAT | O_EXCL, 0600);
	if (fd < 0 || write(fd, s, sizeof(s)) != sizeof(s) || fsync(fd) < 0) {
		unlink(SEED);
		fail("couldn't save a new seed; the next ssh will ask for keys");
	}
	if (fd >= 0)
		close(fd);
	return 0;
}

/*
 * Map the client's text as binfmt_flat does, from the start of the file to
 * its data (the header's third word); mm/nommu.c then gives every mapping of
 * it the same memory. Returns the open file, or -1.
 */
static int map_client(void)
{
	unsigned long h[4];	/* "bFLT", version, entry, data start */
	int fd = open(CLIENT, O_RDONLY);

	if (fd < 0)
		return -1;
	if (read(fd, h, sizeof(h)) != sizeof(h) ||
	    mmap(NULL, h[3], PROT_READ | PROT_EXEC, MAP_PRIVATE, fd, 0) == MAP_FAILED) {
		close(fd);
		return -1;
	}
	return fd;
}

/* "ssh-hold": fd 0 is a pipe to the ssh that started this one */
static int hold(void)
{
	int fd = map_client();

	/* the lock says that one of these is there already */
	if (fd < 0 || flock(fd, LOCK_EX | LOCK_NB) < 0)
		return 0;
	setsid();
	chdir("/");
	close(0);
	close(1);
	close(2);
	for (;;)
		pause();
}

/* start ssh-hold and wait until it has the mapping, or has ended */
static void start_hold(void)
{
	static char *argv[] = { (char *)"ssh-hold", NULL };
	int p[2];
	pid_t pid;
	char c;

	if (pipe(p) < 0)
		return;
	pid = vfork();
	if (pid == 0) {
		dup2(p[1], 0);
		close(p[0]);
		close(p[1]);
		execv("/bin/ssh", argv);
		_exit(127);
	}
	close(p[1]);
	if (pid > 0)
		read(p[0], &c, 1);	/* end of file: it closed its fd 0 */
	close(p[0]);
}

/* its own function, so that nothing here lives in a register across vfork */
static int run(const char *prog, char **argv)
{
	int status;
	pid_t pid;

	/* Ctrl-C is for the program; it decides what to do with it */
	signal(SIGINT, SIG_IGN);
	signal(SIGQUIT, SIG_IGN);
	pid = vfork();
	if (pid == 0) {
		signal(SIGINT, SIG_DFL);
		signal(SIGQUIT, SIG_DFL);
		execv(prog, argv);
		_exit(errno == ENOMEM ? 126 : 127);
	}
	if (pid < 0) {
		fail("vfork failed");
		return 126;
	}
	while (waitpid(pid, &status, 0) < 0)
		if (errno != EINTR)
			return 127;
	return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}

int main(int argc, char **argv)
{
	static char *gen[] = { (char *)"dropbearkey", (char *)"-t", (char *)"ed25519",
			       (char *)"-f", (char *)KEYFILE, NULL };
	const char *name = strrchr(argv[0], '/');
	const char *prog = CLIENT;
	int keygen, err;

	name = name ? name + 1 : argv[0];
	if (strcmp(name, "ssh-hold") == 0)
		return hold();
	keygen = strcmp(name, "ssh-keygen") == 0;
	if (!keygen) {
		/* before asking for keys: no socket() without CONFIG_NET */
		int s = socket(AF_INET, SOCK_STREAM, 0);

		if (s < 0 && errno == ENOSYS) {
			fail("this kernel has no networking. Start Linux with NETLINUX.TTP");
			return 1;
		}
		if (s >= 0)
			close(s);
	}
	umask(077);
	if (keygen) {
		prog = "/usr/libexec/dropbearkey";
		if (argc == 1) {
			if (access(KEYFILE, F_OK) == 0) {
				fail(KEYFILE " is already there");
				return 1;
			}
			mkdir("/root/.ssh", 0700);
			argv = gen;
		}
	}
	if ((argc > 1 || keygen) && seed() < 0)
		return 1;
	/* mapped here first: without the block there is no point in going on */
	if (!keygen) {
		if (map_client() < 0) {
			fail("no 128 KB of memory in one piece. Exit the shells on Alt+F2 and\n"
			     "stlx ssh: Alt+F3 and try again, or reboot");
			return 126;
		}
		start_hold();
	}

	err = run(prog, argv);
	/* binfmt_flat kills a program whose text or data finds no block */
	if (err == 126 || err == 128 + SIGSEGV || err == 128 + SIGKILL)
		fail("the program could not run, most likely out of memory");
	return err;
}
