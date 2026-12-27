// SPDX-License-Identifier: GPL-2.0
/*
 * sliphold: keep the serial port open that slipup (userland/slipup.c) hands
 * over as fd 0. The SLIP line discipline, and sl0 with it, lasts only while
 * someone has the port open. This stays resident for as long as sl0 is up,
 * so it has no C library: slipup waiting here itself would hold on to a copy
 * of uClibc's text and thread tables for one system call.
 *
 * Nothing here may touch data: without crt1 the data register a5 is not set.
 *
 * stlx-build: nostdlib
 */
#define __NR_pause	29
#define __NR_setsid	66

static inline __attribute__((always_inline)) long syscall0(long nr)
{
	register long d0 __asm__("d0") = nr;

	__asm__ volatile("trap #0" : "+d" (d0) : : "memory", "cc");
	return d0;
}

/* never read; elf2flt refuses a program without a single relocation */
void *const volatile reloc __attribute__((used)) = (void *)&reloc;

void _start(void)
{
	syscall0(__NR_setsid);		/* out of reach of the shell's Ctrl-C */
	for (;;)
		syscall0(__NR_pause);
}
