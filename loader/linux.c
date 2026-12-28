// SPDX-License-Identifier: GPL-2.0
/*
 * LINUX.TTP: start the Atari ST no-MMU Linux kernel from TOS.
 *
 *   LINUX.TTP [kernel=<file>] [initrd=<file>] [addr=<hex>] [cpu=8|16]
 *             [cache=on|off] -- <kernel command line>
 *
 * NETLINUX.TTP is the same program for the kernel with networking. TOS does
 * not tell a program its own name, so tools/ttpbuild.sh builds it twice:
 *
 *   built as       started as     config file    kernel, unless kernel= says
 *   (default)      LINUX.TTP      LINUX.CFG      VMLINUX.BIN
 *   -DNET          NETLINUX.TTP   NETLINUX.CFG   NETLINUX.BIN
 *
 * Started with an empty parameter line, the program reads the same words
 * from its config file in its directory instead: the lines joined with spaces, a
 * '#' starting a comment that runs to the end of its line, CR LF or LF line
 * ends. The desktop's parameter dialog takes about 53 characters and EmuCON
 * 76, which a real command line outgrows; the file does not. A parameter
 * line of one word without '=' (and not "--") names another such file,
 *
 *   LINUX.TTP INSTALL.CFG
 *
 * which is how the release starts its installer while LINUX.CFG holds the
 * boot line. Any other typed line is used as typed and no file is read.
 *
 * Files are opened through GEMDOS relative to the current directory, which
 * TOS sets to the program's directory when it starts a program from the
 * desktop. That directory is also handed to the kernel as the last word of
 * its command line, "stlxdir=/FOLDER" (Unix form, no drive, "/" for the
 * root directory), so the installer can look for ROOT.TGZ and LINUX.CFG
 * where this program was started from. The kernel passes a word it does
 * not know to init as an environment variable.
 * The kernel image (vmlinux.bin) and an optional initramfs cpio are
 * read into this program's TPA, then a stub copied to the top of RAM moves
 * the kernel to its link address (0x1000, or addr=), the initrd to the top
 * of RAM, and enters the kernel with the handoff block described in
 * docs/boot-handoff.md: RAM end from phystop, the command line, the initrd,
 * the screen base and the _MCH cookie. The program refuses to run on less
 * than 4 MB. On a Mega STE, cpu= and cache= set the CPU control register
 * ($ffff8e21) before the jump; by default it stays as TOS left it.
 *
 * Built with the uClinux gcc and -mpcrel (tools/ttpbuild.sh): no pointers in
 * initialised data, nothing that needs an absolute address. Written against
 * TOS as documented in the Atari Compendium; runs on EmuTOS in Hatari and
 * is meant for TOS 1.04 upwards on the real machines.
 */

typedef unsigned long u32;
typedef unsigned short u16;
typedef unsigned char u8;

#ifdef NET
#define PROG		"NETLINUX.TTP"
#define CFG_NAME	"NETLINUX.CFG"
#define KERNEL_NAME	"NETLINUX.BIN"
#else
#define PROG		"LINUX.TTP"
#define CFG_NAME	"LINUX.CFG"
#define KERNEL_NAME	"VMLINUX.BIN"
#endif

struct basepage {
	u32 p_lowtpa, p_hitpa;
	u32 p_tbase, p_tlen, p_dbase, p_dlen, p_bbase, p_blen;
	u32 p_dta, p_parent, p_reserved, p_env;
	u8 p_undef[80];
	u8 p_cmdlin[128];		/* length byte, then the arguments */
};

/* The handoff block, docs/boot-handoff.md */
struct handoff {
	u32 magic, version, ram_end, screen, cmdline;
	u32 initrd_start, initrd_end, machine;
};
#define HANDOFF_MAGIC	0x53544c58UL
#define HANDOFF_VERSION	1

#define KERNEL_ADDR_DEFAULT	0x1000UL
#define KERNEL_HEADROOM		0x40000UL	/* bss and early allocations */
#define MIN_RAM			0x400000UL
#define SCREEN_SIZE		0x8000UL
#define PAGE			0x1000UL

/* layout of the stub page: code first, then the block, then the command line */
#define STUB_BLOCK_OFF		0x800
#define STUB_CMDLINE_OFF	0x900
#define CMDLINE_MAX		0x100

#define SYSVAR(type, addr)	(*(volatile type *)(addr))
#define PHYSTOP			SYSVAR(u32, 0x42e)
#define V_BAS_AD		SYSVAR(u32, 0x44e)
#define P_COOKIES		SYSVAR(u32, 0x5a0)
#define COOKIE_MCH		0x5f4d4348UL	/* "_MCH" */
#define MCH_MEGASTE		0x00010010UL

#define MFP_IERA		SYSVAR(u8, 0xfffffa07)
#define MFP_IERB		SYSVAR(u8, 0xfffffa09)
#define MFP_IPRA		SYSVAR(u8, 0xfffffa0b)
#define MFP_IPRB		SYSVAR(u8, 0xfffffa0d)
#define MFP_ISRA		SYSVAR(u8, 0xfffffa0f)
#define MFP_ISRB		SYSVAR(u8, 0xfffffa11)
#define DMA_MODE		SYSVAR(u16, 0xffff8606)
#define MSTE_CPU_CTRL		SYSVAR(u8, 0xffff8e21)

extern char stub_start[], stub_end[];

/* GEMDOS. Trap #1 clobbers d0-d2 and a0-a2. */
#define GEMDOS_CLOBBER "d1", "d2", "a0", "a1", "a2", "memory", "cc"

static long Cconws(const char *s)
{
	register long r __asm__("d0");

	__asm__ volatile("movel %1,%%sp@-\n\tmovew #9,%%sp@-\n\ttrap #1\n\taddql #6,%%sp"
			 : "=r"(r) : "r"(s) : GEMDOS_CLOBBER);
	return r;
}

static long Super(u32 stack)
{
	register long r __asm__("d0");

	__asm__ volatile("movel %1,%%sp@-\n\tmovew #0x20,%%sp@-\n\ttrap #1\n\taddql #6,%%sp"
			 : "=r"(r) : "r"(stack) : GEMDOS_CLOBBER);
	return r;
}

static long Fopen(const char *name, u16 mode)
{
	register long r __asm__("d0");

	__asm__ volatile("movew %2,%%sp@-\n\tmovel %1,%%sp@-\n\tmovew #0x3d,%%sp@-\n\ttrap #1\n\taddql #8,%%sp"
			 : "=r"(r) : "r"(name), "r"(mode) : GEMDOS_CLOBBER);
	return r;
}

static long Fclose(u16 fd)
{
	register long r __asm__("d0");

	__asm__ volatile("movew %1,%%sp@-\n\tmovew #0x3e,%%sp@-\n\ttrap #1\n\taddql #4,%%sp"
			 : "=r"(r) : "r"(fd) : GEMDOS_CLOBBER);
	return r;
}

static long Fread(u16 fd, u32 count, void *buf)
{
	register long r __asm__("d0");

	__asm__ volatile("movel %3,%%sp@-\n\tmovel %2,%%sp@-\n\tmovew %1,%%sp@-\n\tmovew #0x3f,%%sp@-\n\ttrap #1\n\tlea %%sp@(12),%%sp"
			 : "=r"(r) : "r"(fd), "r"(count), "r"(buf) : GEMDOS_CLOBBER);
	return r;
}

static long Dgetpath(char *buf, u16 drive)
{
	register long ret __asm__("d0");

	__asm__ volatile("movew %2,%%sp@-\n\tmovel %1,%%sp@-\n\tmovew #0x47,%%sp@-\n\ttrap #1\n\taddql #8,%%sp"
			 : "=r"(ret) : "g"(buf), "g"(drive) : GEMDOS_CLOBBER);
	return ret;
}

static long Fseek(long offset, u16 fd, u16 mode)
{
	register long r __asm__("d0");

	__asm__ volatile("movew %3,%%sp@-\n\tmovew %2,%%sp@-\n\tmovel %1,%%sp@-\n\tmovew #0x42,%%sp@-\n\ttrap #1\n\tlea %%sp@(10),%%sp"
			 : "=r"(r) : "r"(offset), "r"(fd), "r"(mode) : GEMDOS_CLOBBER);
	return r;
}

/* Minimal string and output helpers; no libc here. */
static int str_eq(const char *a, const char *b)
{
	while (*a && *a == *b) {
		a++;
		b++;
	}
	return *a == *b;
}

/* if s starts with key, return the rest, else 0 */
static const char *str_opt(const char *s, const char *key)
{
	while (*key) {
		if (*s++ != *key++)
			return 0;
	}
	return s;
}

static char *put_str(char *p, const char *s)
{
	while (*s)
		*p++ = *s++;
	return p;
}

static char *put_dec(char *p, u32 v)
{
	char tmp[10];
	int n = 0;

	do {
		tmp[n++] = '0' + v % 10;
		v /= 10;
	} while (v);
	while (n)
		*p++ = tmp[--n];
	return p;
}

static char *put_hex(char *p, u32 v)
{
	int i;

	*p++ = '$';
	for (i = 28; i >= 0; i -= 4) {
		if (i && !(v >> i) && i > 12)
			continue;	/* at least four digits */
		*p++ = "0123456789abcdef"[(v >> i) & 15];
	}
	return p;
}

static char line[192];

static void say(const char *s)
{
	Cconws(PROG ": ");
	Cconws(s);
	Cconws("\r\n");
}

static void say_file(const char *what, const char *name, u32 bytes, u32 addr)
{
	char *p = line;

	p = put_str(p, what);
	*p++ = ' ';
	p = put_str(p, name);
	p = put_str(p, ": ");
	p = put_dec(p, bytes);
	p = put_str(p, " bytes -> ");
	p = put_hex(p, addr);
	*p = 0;
	say(line);
}

static u32 parse_hex(const char *s)
{
	u32 v = 0;

	if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X'))
		s += 2;
	else if (*s == '$')
		s++;
	for (; *s; s++) {
		char c = *s | 0x20;

		if (c >= '0' && c <= '9')
			v = (v << 4) | (c - '0');
		else if (c >= 'a' && c <= 'f')
			v = (v << 4) | (c - 'a' + 10);
		else
			return 0;
	}
	return v;
}

/*
 * Read a whole file into buf, if it fits below limit. Returns the length,
 * 0 on any error (a message has been printed).
 */
static u32 read_file(const char *name, u8 *buf, u32 limit)
{
	long fd, size, got;

	fd = Fopen(name, 0);
	if (fd < 0) {
		char *p = put_str(line, "cannot open ");

		p = put_str(p, name);
		p = put_str(p, " (GEMDOS error ");
		p = put_dec(p, (u32)-fd);
		*p++ = ')';
		*p = 0;
		say(line);
		return 0;
	}
	size = Fseek(0, fd, 2);
	Fseek(0, fd, 0);
	if (size <= 0 || (u32)buf + (((u32)size + 3) & ~3UL) > limit) {
		char *p = put_str(line, name);

		p = put_str(p, " does not fit in memory (");
		p = put_dec(p, (u32)size);
		p = put_str(p, " bytes, ");
		p = put_dec(p, (limit - (u32)buf) / 1024);
		p = put_str(p, " KB free)");
		*p = 0;
		say(line);
		Fclose(fd);
		return 0;
	}
	got = Fread(fd, size, buf);
	Fclose(fd);
	if (got != size) {
		char *p = put_str(line, "short read on ");

		p = put_str(p, name);
		*p = 0;
		say(line);
		return 0;
	}
	return size;
}

static u32 cookie(u32 id)
{
	volatile u32 *jar = (volatile u32 *)P_COOKIES;

	if (!jar)
		return 0;
	for (; jar[0]; jar += 2) {
		if (jar[0] == id)
			return jar[1];
	}
	return 0;
}

#define ARGS_MAX	512		/* the joined file; the basepage gives 126 */

static char args[ARGS_MAX];
static char cfg[1024];
static char cfg_name[80];	/* CFG_NAME or the file named on the line */
static char folder[80];		/* "stlxdir=" + a GEMDOS path (64 + 1) */

/* "<the config file's name><text>" as one line on the console */
static void say_cfg(const char *text)
{
	char *q = put_str(put_str(line, cfg_name), text);

	*q = 0;
	say(line);
}

/*
 * The words of the file cfg_name into args: every line joined with one
 * space, a '#' and the rest of its line dropped, CR, LF and tabs as
 * spaces, runs of spaces collapsed. Returns the length, 0 when there is no
 * file or it does not fit (a message has been printed for the latter).
 */
static int read_cfg(void)
{
	long fd, got, i, n = 0;
	int space = 1, comment = 0;

	fd = Fopen(cfg_name, 0);
	if (fd < 0)
		return 0;
	got = Fread(fd, sizeof(cfg), cfg);
	Fclose(fd);
	if (got <= 0)
		return 0;
	if (got == sizeof(cfg)) {
		say_cfg(" is longer than 1023 bytes");
		return 0;
	}
	for (i = 0; i < got; i++) {
		char c = cfg[i];

		if (c == '\n' || c == '\r') {
			comment = 0;
			c = ' ';
		} else if (comment) {
			continue;
		} else if (c == '#') {
			comment = 1;
			continue;
		} else if (c == '\t') {
			c = ' ';
		}
		if (c == ' ') {
			if (space)
				continue;
			space = 1;
		} else {
			space = 0;
		}
		if (n == ARGS_MAX - 1) {
			say_cfg(" holds more than 511 characters of options");
			return 0;
		}
		args[n++] = c;
	}
	while (n && args[n - 1] == ' ')
		n--;
	args[n] = 0;
	return n;
}

/* "stlxdir=/FOLDER": the current directory in Unix form, without the drive */
static void folder_word(void)
{
	char *p = put_str(folder, "stlxdir="), *q;

	*p = 0;
	if (Dgetpath(p, 0) < 0 || !*p)
		put_str(p, "\\");
	for (q = p; *q; q++)
		if (*q == '\\')
			*q = '/';
}

long ttp_main(struct basepage *bp)
{
	const char *kernel = KERNEL_NAME, *initrd = 0, *cmdline = "";
	int cpu = 0, cache = 0;	/* 0 untouched, 8/16, 1 off / 2 on */
	u32 kaddr = KERNEL_ADDR_DEFAULT;
	u32 ksize, isize = 0, kround, iround = 0;
	u32 ksrc, isrc = 0, idst = 0, stub_page, buf, machine, phystop, screen;
	struct handoff *h;
	char *p, *q, *end;
	long old_ssp;
	int n, i;

	say("Linux on a no-MMU Atari ST, stlx (docs/boot-handoff.md)");

	/* the command line, as TOS hands it over: a length byte then text */
	n = bp->p_cmdlin[0];
	if (n > 126)
		n = 126;
	for (i = 0; i < n; i++)
		args[i] = bp->p_cmdlin[1 + i];
	args[n] = 0;
	for (i = 0; i < n && args[i] == ' '; i++)
		;
	*put_str(cfg_name, CFG_NAME) = 0;
	if (i < n) {
		/* one word without '=', not "--": the name of a config file */
		int j = i, eq = 0;

		while (j < n && args[j] != ' ') {
			if (args[j] == '=')
				eq = 1;
			j++;
		}
		p = args + j;
		while (p < args + n && *p == ' ')
			p++;
		if (p == args + n && !eq && j - i < (int)sizeof(cfg_name) &&
		    !(j - i == 2 && args[i] == '-' && args[i + 1] == '-')) {
			args[j] = 0;
			*put_str(cfg_name, args + i) = 0;
			n = read_cfg();
			if (!n) {
				say_cfg(": no such file in this folder, or no options in it");
				return 1;
			}
			i = -1;		/* read: say so below */
		}
	}
	if (i == n) {
		/* nothing typed: the config file in this directory */
		n = read_cfg();
		if (!n) {
			say("no parameters and no " CFG_NAME " in this folder");
			say("usage: " PROG " [kernel=<file>] [initrd=<file>] [addr=<hex>]");
			say("       [cpu=8|16] [cache=on|off] -- <kernel command line>");
			say("   or: " PROG " <config file>, the same words in a file,");
			say("       one or more lines, # a comment; " CFG_NAME " if none typed");
			return 1;
		}
		i = -1;
	}
	if (i < 0) {
		q = put_str(put_str(line, cfg_name), ": ");
		for (i = 0; args[i] && q < line + sizeof(line) - 4; i++)
			*q++ = args[i];
		if (args[i])
			q = put_str(q, "...");
		*q = 0;
		say(line);
	}
	folder_word();

	/* loader options up to "--", then the kernel command line verbatim */
	p = args;
	end = args + n;
	while (p < end) {
		const char *v;

		while (*p == ' ')
			p++;
		if (!*p)
			break;
		q = p;
		while (*q && *q != ' ')
			q++;
		if (*q)
			*q++ = 0;
		if (str_eq(p, "--")) {
			cmdline = q < end ? q : "";
			break;
		}
		if ((v = str_opt(p, "kernel=")))
			kernel = v;
		else if ((v = str_opt(p, "initrd=")))
			initrd = v;
		else if ((v = str_opt(p, "addr=")))
			kaddr = parse_hex(v);
		else if ((v = str_opt(p, "cpu=")))
			cpu = str_eq(v, "16") ? 16 : str_eq(v, "8") ? 8 : -1;
		else if ((v = str_opt(p, "cache=")))
			cache = str_eq(v, "on") ? 2 : str_eq(v, "off") ? 1 : -1;
		else {
			q = put_str(line, "unknown option ");
			q = put_str(q, p);
			*q = 0;
			say(line);
			return 1;
		}
		p = q;
	}
	if (!kernel || !*kernel || cpu < 0 || cache < 0 || !kaddr || (kaddr & 3)) {
		say("usage: " PROG " [kernel=<file>] [initrd=<file>] [addr=<hex>]");
		say("       [cpu=8|16] [cache=on|off] -- <kernel command line>");
		return 1;
	}

	old_ssp = Super(0);
	phystop = PHYSTOP;
	screen = V_BAS_AD;
	machine = cookie(COOKIE_MCH);

	if (phystop < MIN_RAM) {
		p = put_str(line, "needs 4096 KB of RAM, this machine has ");
		p = put_dec(p, phystop / 1024);
		p = put_str(p, " KB");
		*p = 0;
		say(line);
		Super(old_ssp);
		return 1;
	}

	/*
	 * Memory: our TPA runs from the basepage to p_hitpa. Files go right
	 * after our bss; the last whole page below p_hitpa takes the stub,
	 * the handoff block and the command line; the initrd, if any, lands
	 * page aligned directly below that page.
	 */
	buf = (bp->p_bbase + bp->p_blen + 15) & ~15UL;
	stub_page = (bp->p_hitpa & ~(PAGE - 1)) - PAGE;
	if (stub_page <= buf + PAGE || stub_end - stub_start > STUB_BLOCK_OFF) {
		say("no room in the TPA");
		Super(old_ssp);
		return 1;
	}

	ksrc = buf;
	ksize = read_file(kernel, (u8 *)ksrc, stub_page);
	if (!ksize) {
		Super(old_ssp);
		return 1;
	}
	kround = (ksize + 3) & ~3UL;
	say_file("kernel", kernel, ksize, kaddr);

	if (initrd) {
		isrc = ksrc + kround;
		isize = read_file(initrd, (u8 *)isrc, stub_page);
		if (!isize) {
			Super(old_ssp);
			return 1;
		}
		iround = (isize + 3) & ~3UL;
		idst = (stub_page - iround) & ~(PAGE - 1);
		say_file("initrd", initrd, isize, idst);
	}

	if (kaddr + kround + KERNEL_HEADROOM > (initrd ? idst : stub_page)) {
		say("kernel too big for this RAM layout");
		Super(old_ssp);
		return 1;
	}

	/* the stub page: code, handoff block, command line */
	for (i = 0; i < stub_end - stub_start; i++)
		((u8 *)stub_page)[i] = stub_start[i];
	h = (struct handoff *)(stub_page + STUB_BLOCK_OFF);
	h->magic = HANDOFF_MAGIC;
	h->version = HANDOFF_VERSION;
	h->ram_end = phystop;
	h->screen = screen;
	h->cmdline = stub_page + STUB_CMDLINE_OFF;
	h->initrd_start = initrd ? idst : 0;
	h->initrd_end = initrd ? idst + isize : 0;
	h->machine = machine;
	q = (char *)h->cmdline;
	for (i = 0; cmdline[i] && i < CMDLINE_MAX - 1; i++)
		q[i] = cmdline[i];
	q[i] = 0;
	/* then our folder as the last word, for the installer */
	if (i + 1 + (long)(put_str(line, folder) - line) >= CMDLINE_MAX - 1) {
		say("the kernel command line is longer than 255 characters");
		Super(old_ssp);
		return 1;
	}
	if (i)
		q[i++] = ' ';
	put_str(q + i, folder);
	cmdline = q;

	p = put_str(line, "RAM ");
	p = put_dec(p, phystop / 1024);
	p = put_str(p, " KB, screen ");
	p = put_hex(p, screen);
	p = put_str(p, ", machine ");
	p = put_hex(p, machine);
	p = put_str(p, ", command line: ");
	*p = 0;
	Cconws(PROG ": ");
	Cconws(line);
	Cconws(*cmdline ? cmdline : "(kernel default)");
	Cconws("\r\n");

	if (cpu || cache) {
		if (machine == MCH_MEGASTE) {
			u8 v = MSTE_CPU_CTRL;

			if (cpu)
				v = (v & ~1) | (cpu == 16);
			if (cache)
				v = (v & ~2) | (cache == 2 ? 2 : 0);
			MSTE_CPU_CTRL = v;
			say(cpu == 16 ? "Mega STE: 16 MHz" : cpu == 8 ? "Mega STE: 8 MHz" : "Mega STE: cache set");
		} else {
			say("cpu=/cache= ignored: not a Mega STE");
		}
	}

	/*
	 * Point of no return. Interrupts off at the CPU and at the MFP, the
	 * ST DMA controller reset to idle (toggling the R/W bit resets it),
	 * then the stub, which does not come back.
	 */
	__asm__ volatile("movew #0x2700,%%sr" : : : "memory");
	MFP_IERA = 0;
	MFP_IERB = 0;
	MFP_IPRA = 0;
	MFP_IPRB = 0;
	MFP_ISRA = 0;
	MFP_ISRB = 0;
	DMA_MODE = 0x190;
	DMA_MODE = 0x090;

	{
		register u32 r_a0 __asm__("a0") = ksrc;
		register u32 r_a1 __asm__("a1") = kaddr;
		register u32 r_d0 __asm__("d0") = kround;
		register u32 r_a2 __asm__("a2") = isrc + iround;
		register u32 r_a3 __asm__("a3") = idst + iround;
		register u32 r_d1 __asm__("d1") = iround;
		register u32 r_a4 __asm__("a4") = (u32)h;
		register u32 r_a5 __asm__("a5") = kaddr;
		register u32 r_a6 __asm__("a6") = stub_page;

		__asm__ volatile("jmp %%a6@"
				 : : "r"(r_a0), "r"(r_a1), "r"(r_d0), "r"(r_a2),
				     "r"(r_a3), "r"(r_d1), "r"(r_a4), "r"(r_a5),
				     "r"(r_a6));
	}
	return 1;		/* not reached */
}
