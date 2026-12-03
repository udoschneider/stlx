/* SPDX-License-Identifier: GPL-2.0
 *
 * LINUX.TTP: program entry and the copy stub.
 *
 * Everything in this program is position independent (gcc -mpcrel, and only
 * pc-relative branches here), so the GEMDOS program header carries no
 * relocation table and the code runs wherever TOS loads it.
 */
	.section .text.entry,"ax"
	.globl	_start
_start:
	| TOS enters with the basepage address at 4(sp) and the stack at the
	| top of the TPA, which the copy stub is going to overwrite: switch to
	| our own stack before anything else.
	movel	%sp@(4),%d0
	lea	stack_end(%pc),%sp
	movel	%d0,%sp@-
	jbsr	ttp_main
	| ttp_main returns only when the kernel was not started; d0 = exit code
	movew	%d0,%sp@-
	movew	#0x4c,%sp@-		| Pterm(code)
	trap	#1

	.text
/*
 * The copy stub. ttp_main copies it to the top of RAM (docs/boot-handoff.md)
 * and jumps to it there, with interrupts off (SR = $2700) and:
 *   a0 kernel source, a1 kernel destination, d0 kernel length in bytes
 *      (a multiple of 4, not 0)
 *   a2 end of the initrd source, a3 end of the initrd destination, d1 initrd
 *      length in bytes (a multiple of 4; 0 = no initrd)
 *   a4 handoff block, a5 kernel entry point
 * The kernel moves down in memory (its destination is below its source) and
 * the initrd moves up, so each copy runs in the direction that is safe when
 * source and destination overlap. Then the kernel is entered as the handoff
 * document says: d0 = "STLX", a0 = block.
 */
	.globl	stub_start, stub_end
stub_start:
	lsrl	#2,%d0
1:	movel	%a0@+,%a1@+
	subql	#1,%d0
	jne	1b
	lsrl	#2,%d1
	jeq	3f
2:	movel	%a2@-,%a3@-
	subql	#1,%d1
	jne	2b
3:	movel	#0x53544c58,%d0
	movel	%a4,%a0
	jmp	%a5@
stub_end:

	.bss
	.balign	4
stack:	.skip	4096
stack_end:

	.section .note.GNU-stack,"",%progbits
