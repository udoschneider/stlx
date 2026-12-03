/* SPDX-License-Identifier: GPL-2.0
 *
 * The first /init: a bFLT program with no libc, for the first-boot milestone.
 * It prints a line, mounts /proc, prints MemTotal/MemFree and the rest of
 * /proc/meminfo as "free memory after init", and asks the kernel to power
 * off, which Hatari honours through NatFeats NF_SHUTDOWN (so the emulator
 * exits). Falls back to sleeping in pause() if power-off returns.
 *
 * m68k Linux syscall ABI: number in d0, arguments in d1-d5, trap #0.
 * Position independent: only pc-relative addressing, so the flat loader
 * needs no relocations. BusyBox replaces this in the next milestone.
 */
	.text
	.globl	_start
_start:
	moveq	#4,%d0			| write(1, banner, len)
	moveq	#1,%d1
	lea	banner(%pc),%a0
	movel	%a0,%d2
	movel	#banner_end-banner,%d3
	trap	#0

	moveq	#21,%d0			| mount("proc", "/proc", "proc", 0, NULL)
	lea	s_proc(%pc),%a0
	movel	%a0,%d1
	lea	s_procdir(%pc),%a0
	movel	%a0,%d2
	lea	s_proc(%pc),%a0
	movel	%a0,%d3
	moveq	#0,%d4
	moveq	#0,%d5
	trap	#0

	moveq	#5,%d0			| fd = open("/proc/meminfo", O_RDONLY, 0)
	lea	s_meminfo(%pc),%a0
	movel	%a0,%d1
	moveq	#0,%d2
	moveq	#0,%d3
	trap	#0
	tstl	%d0
	bmis	nomeminfo
	movel	%d0,%d6

	moveq	#3,%d0			| n = read(fd, buf, sizeof buf)
	movel	%d6,%d1
	lea	buf(%pc),%a0
	movel	%a0,%d2
	movel	#buf_end-buf,%d3
	trap	#0
	tstl	%d0
	bles	nomeminfo

	movel	%d0,%d3			| write(1, buf, n)
	moveq	#4,%d0
	moveq	#1,%d1
	lea	buf(%pc),%a0
	movel	%a0,%d2
	trap	#0

done:
	moveq	#4,%d0			| write(1, bye, len)
	moveq	#1,%d1
	lea	bye(%pc),%a0
	movel	%a0,%d2
	movel	#bye_end-bye,%d3
	trap	#0

	moveq	#88,%d0			| reboot(MAGIC1, MAGIC2, POWER_OFF, NULL)
	movel	#0xfee1dead,%d1
	movel	#672274793,%d2
	movel	#0x4321fedc,%d3
	moveq	#0,%d4
	trap	#0

sleep:
	moveq	#29,%d0			| pause()
	trap	#0
	bras	sleep

nomeminfo:
	moveq	#4,%d0			| write(1, nomem, len)
	moveq	#1,%d1
	lea	nomem(%pc),%a0
	movel	%a0,%d2
	movel	#nomem_end-nomem,%d3
	trap	#0
	bras	done

banner:	.ascii	"stlx init: hello from user space on the Atari ST\n"
banner_end:
bye:	.ascii	"stlx init: done, powering off\n"
bye_end:
nomem:	.ascii	"stlx init: /proc/meminfo not readable\n"
nomem_end:
s_proc:	.asciz	"proc"
s_procdir: .asciz "/proc"
s_meminfo: .asciz "/proc/meminfo"
	.even
buf:	.space	1536
buf_end:
