// SPDX-License-Identifier: GPL-2.0
/*
 * acsipart: print an ACSI disk's Atari (AHDI) partition table the way the
 * kernel numbers it, for the installer.
 *
 * The installer must name the partition it is about to format by the
 * number the kernel gives it (/dev/acsi0pN), and the kernel exposes no
 * partition starts or ids without sysfs (CONFIG_SYSFS is off; /proc/partitions
 * has sizes only). So this program reads the root sector itself and walks it
 * exactly as block/partitions/atari.c does (the loop below is that code,
 * GPLv2, adapted): the four primary entries in order, slot numbers advancing
 * over inactive entries too; an XGM entry replaced by the chain of
 * sub-partitions it points at (one slot each, the layout HDDRIVER writes for
 * more than four partitions); the ICD entries at 0x156 only when there was
 * no XGM chain and the first ICD entry carries an accepted id; at most 15
 * slots (the ACSI driver's 16 minors). Then it applies what the block core
 * does with each entry (block/partitions/core.c, blk_add_partition): a
 * zero-size partition gets no device, one starting past the end of the
 * device neither, one running past the end is truncated to the device.
 *
 * Every slot is cross-checked against /proc/partitions, the one view of the
 * kernel's table user space has: the size there (in 1 KB blocks, so an odd
 * sector count loses its last sector) must be the size computed here, and a
 * slot present on one side only is a mismatch. A mismatch means
 * this program and the kernel disagree about the table, and the installer
 * refuses to write anything.
 *
 * Usage: acsipart /dev/acsiN
 * One line per slot the kernel would create:
 *   N ID START SECTORS KIND CONTENT CHECK [beyond-end]
 *   N        the slot: /dev/acsiNpN
 *   ID       the three-letter id (GEM, BGM, LNX, RAW, SWP, ...)
 *   START    first sector, SECTORS the size the kernel sees (512-byte sectors)
 *   KIND     TOS (GEM/BGM), Linux (LNX/RAW/SWP) or other
 *   CONTENT  what the first blocks hold: fat, ext2, empty (all zero) or data
 *   CHECK    ok, or kernel=BLOCKS when /proc/partitions says otherwise (its
 *            1 KB blocks), or missing when the kernel has no such partition
 *   beyond-end  the table's size runs past the device; SECTORS is truncated
 * A first line "disk NAME SECTORS HDSIZ" gives the device's size from the
 * kernel and the root sector's hd_siz field.
 *
 * Exit status: 0 every slot checks out; 1 the root sector holds no Atari
 * partition table; 2 usage or a read error; 3 a slot mismatches the kernel's
 * table.
 *
 * Built as a bFLT binary with uClibc-ng by tools/userbuild.sh.
 */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <unistd.h>

#define SECTOR		512
#define LIMIT		16		/* the ACSI driver's minors per target */
#define XGM		"XGM"

struct partition_info {
	uint8_t flg;			/* bit 0: active; bit 7: bootable */
	char id[3];
	uint32_t st;			/* big-endian: start sector */
	uint32_t siz;			/* big-endian: size in sectors */
} __attribute__((packed));

struct rootsector {
	char unused[0x156];
	struct partition_info icdpart[8];
	char unused2[0xc];
	uint32_t hd_siz;
	struct partition_info part[4];
	uint32_t bsl_st;
	uint32_t bsl_cnt;
	uint16_t checksum;
} __attribute__((packed));

struct slot {
	int used;
	char id[4];
	uint32_t start, size;		/* as the table says */
	uint32_t ksize;			/* as the kernel sees it (truncated), 0 when no device */
	int beyond;
};

static int fd;
static const char *dev;
static uint64_t capacity;		/* sectors */
static struct slot slots[LIMIT];

static uint32_t be32(uint32_t v)
{
	const uint8_t *p = (const uint8_t *)&v;

	return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

static int isalnum_c(char c)
{
	return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
}

static int read_sector(uint64_t sector, void *buf, size_t len)
{
	if (lseek(fd, (off_t)(sector * SECTOR), SEEK_SET) < 0)
		return -1;
	return read(fd, buf, len) == (ssize_t)len ? 0 : -1;
}

/* atari.c's VALID_PARTITION: is this entry plausible on a device of hdsiz sectors */
static int valid_partition(const struct partition_info *pi, uint64_t hdsiz)
{
	uint32_t st = be32(pi->st), siz = be32(pi->siz);

	return (pi->flg & 1) && isalnum_c(pi->id[0]) && isalnum_c(pi->id[1]) &&
	       isalnum_c(pi->id[2]) && st <= hdsiz && (uint64_t)st + siz <= hdsiz;
}

/* atari.c's OK_id: the ids the ICD fallback accepts */
static int ok_id(const char *s)
{
	return !memcmp(s, "GEM", 3) || !memcmp(s, "BGM", 3) || !memcmp(s, "LNX", 3) ||
	       !memcmp(s, "SWP", 3) || !memcmp(s, "RAW", 3);
}

/* put_partition plus blk_add_partition's treatment of the extent */
static void put(int slot, const char *id, uint32_t start, uint32_t size)
{
	struct slot *s = &slots[slot];

	s->used = 1;
	memcpy(s->id, id, 3);
	s->id[3] = '\0';
	s->start = start;
	s->size = size;
	s->ksize = size;
	if (!size || start >= capacity) {
		s->ksize = 0;			/* no block device for it */
		s->beyond = start >= capacity && size;
	} else if ((uint64_t)start + size > capacity) {
		s->ksize = (uint32_t)(capacity - start);
		s->beyond = 1;
	}
}

/* the walk of block/partitions/atari.c */
static int walk(const struct rootsector *rs)
{
	const struct partition_info *pi;
	uint32_t extensect;
	int slot, part_fmt = 0;

	if (!valid_partition(&rs->part[0], capacity) && !valid_partition(&rs->part[1], capacity) &&
	    !valid_partition(&rs->part[2], capacity) && !valid_partition(&rs->part[3], capacity))
		return 0;

	pi = &rs->part[0];
	for (slot = 1; pi < &rs->part[4] && slot < LIMIT; slot++, pi++) {
		struct rootsector xrs;
		uint32_t partsect;

		if (!(pi->flg & 1))
			continue;
		if (memcmp(pi->id, XGM, 3) != 0) {
			put(slot, pi->id, be32(pi->st), be32(pi->siz));
			continue;
		}
		part_fmt = 1;
		partsect = extensect = be32(pi->st);
		while (1) {
			if (read_sector(partsect, &xrs, sizeof(xrs)) < 0) {
				fprintf(stderr, "acsipart: %s: sector %u: %s\n", dev, partsect,
					strerror(errno));
				return -1;
			}
			if (!(xrs.part[0].flg & 1))
				break;	/* "First sub-partition in extended partition is not valid!" */
			put(slot, xrs.part[0].id, partsect + be32(xrs.part[0].st),
			    be32(xrs.part[0].siz));
			if (!(xrs.part[1].flg & 1))
				break;	/* end of the chain */
			if (memcmp(xrs.part[1].id, XGM, 3) != 0)
				break;	/* "ID of extended partition is not XGM!" */
			partsect = be32(xrs.part[1].st) + extensect;
			if (++slot == LIMIT)
				break;	/* "Maximum number of partitions reached!" */
		}
	}
	if (part_fmt != 1) {
		pi = &rs->icdpart[0];
		if (ok_id(pi->id)) {
			for (; pi < &rs->icdpart[8] && slot < LIMIT; slot++, pi++) {
				if (!((pi->flg & 1) && ok_id(pi->id)))
					continue;
				put(slot, pi->id, be32(pi->st), be32(pi->siz));
			}
		}
	}
	return 1;
}

/* the kernel's size of /dev/acsiNpM in 1 KB blocks from /proc/partitions, -1 when absent */
static long long kernel_blocks(const char *name)
{
	char line[128], nm[32];
	unsigned long maj, min, blocks;
	FILE *f = fopen("/proc/partitions", "r");
	long long r = -1;

	if (!f)
		return -2;
	while (fgets(line, sizeof(line), f)) {
		if (sscanf(line, " %lu %lu %lu %31s", &maj, &min, &blocks, nm) == 4 && !strcmp(nm, name)) {
			r = (long long)blocks;
			break;
		}
	}
	fclose(f);
	return r;
}

/* what the first blocks of a partition hold */
static const char *content(const struct slot *s)
{
	static uint8_t buf[2048];
	size_t i;
	unsigned bps, spc, nfats;

	if (!s->ksize)
		return "none";
	if (read_sector(s->start, buf, sizeof(buf)) < 0)
		return "unreadable";
	/* ext2: superblock at byte 1024, magic 0xEF53 little-endian at +56 */
	if (buf[1024 + 56] == 0x53 && buf[1024 + 57] == 0xEF)
		return "ext2";
	/* FAT: a BIOS parameter block (TOS boot sectors have no 0x55AA and no jump) */
	bps = buf[11] | (buf[12] << 8);
	spc = buf[13];
	nfats = buf[16];
	if ((bps == 512 || bps == 1024 || bps == 2048 || bps == 4096) && spc && !(spc & (spc - 1)) &&
	    (nfats == 1 || nfats == 2) && (buf[17] | (buf[18] << 8)))
		return "fat";
	for (i = 0; i < sizeof(buf); i++)
		if (buf[i])
			return "data";
	return "empty";
}

static const char *kind(const char *id)
{
	if (!memcmp(id, "GEM", 3) || !memcmp(id, "BGM", 3))
		return "TOS";
	if (!memcmp(id, "LNX", 3) || !memcmp(id, "RAW", 3) || !memcmp(id, "SWP", 3))
		return "Linux";
	return "other";
}

int main(int argc, char **argv)
{
	static struct rootsector rs;
	const char *base;
	uint64_t bytes;
	int i, status = 0, r;

	if (argc != 2) {
		fprintf(stderr, "usage: acsipart /dev/acsiN\n");
		return 2;
	}
	dev = argv[1];
	base = strrchr(dev, '/');
	base = base ? base + 1 : dev;
	fd = open(dev, O_RDONLY);
	if (fd < 0) {
		fprintf(stderr, "acsipart: %s: %s\n", dev, strerror(errno));
		return 2;
	}
	if (ioctl(fd, BLKGETSIZE64, &bytes) < 0) {
		fprintf(stderr, "acsipart: %s: BLKGETSIZE64: %s\n", dev, strerror(errno));
		return 2;
	}
	capacity = bytes / SECTOR;
	if (read_sector(0, &rs, sizeof(rs)) < 0) {
		fprintf(stderr, "acsipart: %s: root sector: %s\n", dev, strerror(errno));
		return 2;
	}
	printf("disk %s %llu %u\n", base, (unsigned long long)capacity, be32(rs.hd_siz));
	r = walk(&rs);
	if (r < 0)
		return 2;
	if (r == 0) {
		fprintf(stderr, "acsipart: %s holds no Atari partition table\n", dev);
		return 1;
	}
	for (i = 1; i < LIMIT; i++) {
		struct slot *s = &slots[i];
		char name[32], check[32];
		long long ks;

		if (!s->used)
			continue;
		snprintf(name, sizeof(name), "%sp%d", base, i);
		ks = kernel_blocks(name);
		if (ks == -2)
			snprintf(check, sizeof(check), "no-proc");
		else if (ks < 0 && !s->ksize)
			snprintf(check, sizeof(check), "ok");	/* neither side has a device */
		else if (ks < 0)
			snprintf(check, sizeof(check), "missing");
		else if ((uint64_t)ks != s->ksize / 2)
			snprintf(check, sizeof(check), "kernel=%lld", ks);
		else
			snprintf(check, sizeof(check), "ok");
		if (strcmp(check, "ok"))
			status = 3;
		printf("%d %s %u %u %s %s %s%s\n", i, s->id, s->start, s->ksize, kind(s->id),
		       content(s), check, s->beyond ? " beyond-end" : "");
	}
	/* a kernel partition this walk did not produce is a mismatch as well */
	{
		FILE *f = fopen("/proc/partitions", "r");
		char line[128], nm[32];
		unsigned long maj, min, blocks;
		size_t bl = strlen(base);

		if (f) {
			while (fgets(line, sizeof(line), f)) {
				if (sscanf(line, " %lu %lu %lu %31s", &maj, &min, &blocks, nm) != 4)
					continue;
				if (strncmp(nm, base, bl) || nm[bl] != 'p')
					continue;
				i = atoi(nm + bl + 1);
				if (i <= 0 || i >= LIMIT || !slots[i].used || !slots[i].ksize) {
					printf("%d ? 0 %lu other none extra\n", i, blocks * 2);
					status = 3;
				}
			}
			fclose(f);
		}
	}
	return status;
}
