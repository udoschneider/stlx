/*
 * curvetest: check Dropbear's curve25519.c as patched for the 68000, on the
 * machine it runs on. Built by tools/dropbear-build.sh; tools/ssh-test.sh
 * runs it in Hatari, and tools/dropbear-build.sh -H on the PC (where the
 * patch's C versions are used instead of the assembly).
 *
 * Usage: curvetest [ROUNDS]     (default 300)
 *
 * The field multiply and square are compared with TweetNaCl's own on ROUNDS
 * random inputs and on extreme limbs; then X25519 (RFC 7748) and Ed25519
 * (RFC 8032) test vectors, and damaged signatures that must be refused.
 * The last line is "curvetest: passed" or "curvetest: FAILED"; exit status
 * 0 or 1.
 */
#include "../src/curve25519.c"
#include <sys/time.h>

void genrandom(unsigned char *buf, unsigned int len) { memset(buf, 0, len); }

/* TweetNaCl's M, the reference */
static void refM(gf o, const gf a, const gf b)
{
	i64 i, j, t[31];

	FOR(i, 31) t[i] = 0;
	FOR(i, 16) FOR(j, 16) t[i + j] += a[i] * b[j];
	FOR(i, 15) t[i] += 38 * t[i + 16];
	FOR(i, 16) o[i] = t[i];
	car25519(o);
	car25519(o);
}

static int bad;
static unsigned long seed = 1;

/* signed, and as wide as a limb's: differences below must not wrap */
static long rnd(void)
{
	seed = (seed * 1103515245UL + 12345UL) & 0xffffffffUL;
	return (seed >> 16) & 0xffff;
}

/* limbs as the curve code makes them: reduced, sums, differences, extremes */
static void fill(gf a, int kind)
{
	static const long ext[] = { 0, 0xffff, -0xffffL, 0x1fffe, -0x1fffeL, 1, -1, 0x3fffc, -0x3fffcL, 0x8000 };
	int i;

	FOR(i, 16) switch (kind) {
	case 0: a[i] = rnd(); break;
	case 1: a[i] = rnd() + rnd(); break;
	case 2: a[i] = rnd() - rnd(); break;
	case 3: a[i] = ext[rnd() % 10]; break;
	default: a[i] = ext[kind - 4]; break;
	}
}

static void expect(const char *what, const u8 *got, const u8 *want, int n)
{
	int ok = memcmp(got, want, n) == 0;

	printf("curvetest: %s: %s\n", what, ok ? "ok" : "WRONG");
	bad |= !ok;
}

static void hex(u8 *o, const char *s)
{
	unsigned int v;

	while (*s && sscanf(s, "%2x", &v) == 1) {
		*o++ = v;
		s += 2;
	}
}

static long ms(void)
{
	static struct timeval t0;
	struct timeval t;

	gettimeofday(&t, NULL);
	if (!t0.tv_sec)
		t0 = t;
	return (t.tv_sec - t0.tv_sec) * 1000 + (t.tv_usec - t0.tv_usec) / 1000;
}

static const struct { const char *sk, *pk, *m, *sig; int mlen; } ed[] = {
	{ "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",
	  "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a", "",
	  "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b", 0 },
	{ "c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7",
	  "fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025", "af82",
	  "6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a", 2 },
};

int main(int argc, char **argv)
{
	int i, k, rounds = argc > 1 ? atoi(argv[1]) : 300, wrong = 0, shown = 0;
	u8 a[32], b[32], sk[32], pk[32], m[8], sig[64], out[64];
	unsigned long slen;
	gf x, y, r1, r2;
	long t;

	setvbuf(stdout, NULL, _IOLBF, 256);
	FOR(i, rounds + 100) {
		/* the first 100: every pair of extreme limbs */
		fill(x, i < 100 ? 4 + i / 10 : (int)(rnd() % 4));
		fill(y, i < 100 ? 4 + i % 10 : (int)(rnd() % 4));
		refM(r1, x, y); M(r2, x, y);
		pack25519(a, r1); pack25519(b, r2);
		wrong += memcmp(a, b, 32) != 0;
		FOR(k, 16) wrong += r2[k] < 0 || r2[k] > 0xffff;
		if (wrong && !shown) {
			shown = 1;
			printf("curvetest: first wrong product, a, b:\n");
			FOR(k, 16) printf(" %ld", (long)x[k]);
			printf("\n");
			FOR(k, 16) printf(" %ld", (long)y[k]);
			printf("\n");
		}
		refM(r1, x, x); S(r2, x);
		pack25519(a, r1); pack25519(b, r2);
		wrong += memcmp(a, b, 32) != 0;
		FOR(k, 16) wrong += r2[k] < 0 || r2[k] > 0xffff;
	}
	printf("curvetest: %d products and squares: %d wrong\n", rounds + 100, wrong);
	bad |= wrong != 0;

	t = ms(); FOR(i, 100) M(x, x, y); t = ms() - t;
	printf("curvetest: 100 products: %ld ms\n", t);
	t = ms(); FOR(i, 100) S(x, x); t = ms() - t;
	printf("curvetest: 100 squares: %ld ms\n", t);

	hex(sk, "a546e36bf0527c9d3b16154b82465edd62144c0ac1fc5a18506a2244ba449ac4");
	hex(pk, "e6db6867583030db3594c1a424b15f7c726624ec26b3353b10a903a6d0ab1c4c");
	hex(b, "c3da55379de9c6908e94ea4df28d084f32eccf03491c71f754b4075577a28552");
	t = ms(); dropbear_curve25519_scalarmult(a, sk, pk); t = ms() - t;
	expect("X25519", a, b, 32);
	printf("curvetest: X25519: %ld ms\n", t);

	FOR(i, 2) {
		hex(sk, ed[i].sk); hex(pk, ed[i].pk); hex(m, ed[i].m); hex(sig, ed[i].sig);
		t = ms(); dropbear_ed25519_sign(m, ed[i].mlen, out, &slen, sk, pk); t = ms() - t;
		expect("Ed25519 signature", out, sig, 64);
		printf("curvetest: sign: %ld ms\n", t);
		t = ms(); k = dropbear_ed25519_verify(m, ed[i].mlen, sig, 64, pk); t = ms() - t;
		printf("curvetest: verify: %s, %ld ms\n", k == 0 ? "ok" : "WRONG", t);
		bad |= k != 0;
		if (i == 0)
			sig[3] ^= 1;		/* R */
		else
			m[0] ^= 1;		/* the message */
		k = dropbear_ed25519_verify(m, ed[i].mlen, sig, 64, pk);
		printf("curvetest: damaged: %s\n", k != 0 ? "refused" : "ACCEPTED");
		bad |= k == 0;
	}
	printf("curvetest: %s\n", bad ? "FAILED" : "passed");
	return bad;
}
