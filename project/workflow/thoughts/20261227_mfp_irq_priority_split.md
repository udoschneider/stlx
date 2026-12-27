---
type: code
band: later
summary: |
  Let fast MFP sources (serial RX, later the IKBD) preempt slow ones (Timer C tick) the way
  Linux/m68k 2.2 did with FAST/SLOW interrupts and HSMODEM's FASTINT did under TOS: the slow
  handler masks its own MFP channel and drops the CPU's IPL. Done properly in the ST dispatch and
  irqflags, not as the level-5 tick the fbcon item removed.
---

# MFP interrupt priority split: serial receive above the tick

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-27 |

## 2026-12-27: Initial thought

Split out of the domain-canonicality pass on `completed/20261227_mfp_serial_tty.md`, at the
maintainer's choice (separate item, not folded into the tty driver, not "accept losses at a low
baud").

**The problem.** Every MFP source interrupts at CPU level 6, and the handler runs there. stlx
measured the tick at 4.3–6.2 ms with interrupts off at 16 MHz and context switches at 1–3 ms
(`completed/20261203_fbcon_st_console.md:543-548`, `thoughts/20261203_tick_and_wakeup_cost.md`).
The MFP USART holds one received byte, and at 19200 baud the next one arrives 0.52 ms later. So a
correct serial driver still loses bytes on every tick.

**What practitioners did.**

- **Linux/m68k 2.2** (`arch/m68k/atari/ataints.c`, comment block around lines 55–105, as read by
  the research pass): FAST interrupts run with all interrupts off. SLOW interrupts mask their own
  MFP source and lower the IPL to 2. The IKBD ACIA (`atakeyb.c:788`) and Timer C (`time.c:28`)
  were SLOW, and `atari_MFPser.c` registered serial RX, RX error and TX empty as FAST. So serial
  receive could preempt the tick.
- **HSMODEM FASTINT** (Harun Scheutzow, `MFP_X.TXT`): patches TOS's Timer C routine to run at
  IPL 5, later 4. Per the docs, enough for 57600 receive on an 8 MHz 68000. The docs blame lost
  bytes on "long delay times of the CPU in an Interrupt priority level greater than 5".

**What stlx tried and removed.** The fbcon item ran the tick at level 5 with every MFP channel but
the ACIA masked. It worked, but level 5 counts as interrupts-off for `arch_irqs_disabled_flags()`
and trips `irq_work_tick`'s `BUG_ON`, and it was removed as "a hack around the wrong thing". The
domain suggests the shape was right and the integration was the problem.

**The question for this item:** how to make "slow handler, own channel masked, IPL lowered" fit
today's genirq and irqflags on the ST dispatch so that nothing that checks `irqs_disabled()` is
confused. Read `arch/m68k/include/asm/irqflags.h` (`ALLOWINT` and how m68k defines "disabled")
before designing. Possible routes: run the tick's work from a lowered-IPL section, defer most of
it to a softirq, or define "disabled" for the ST as IPL ≥ 6.

**Limits.** `local_irq_save` / `spin_lock_irqsave` raise to IPL 7, and those stretches stay whatever
the split does. The context-switch stretch (1–3 ms) may still drop bytes at 19200. The tty item's
Mega STE measurement is the evidence for how much this item buys.

**Also helps:** the keyboard's 1.3 ms back-to-back overrun case from the fbcon item, if the IKBD
becomes FAST too.

## References

- `completed/20261227_mfp_serial_tty.md`: the consumer whose measurement decides the urgency.
- `thoughts/20261203_tick_and_wakeup_cost.md`: shortens the stretch, where this item lets serial
  receive preempt it. They complement each other.
- `completed/20261203_fbcon_st_console.md` § the overrun findings and the removed level-5 variant.
- Linux 2.2.26 `arch/m68k/atari/ataints.c`, `drivers/char/atari_MFPser.c`
  (<https://cdn.kernel.org/pub/linux/kernel/v2.2/linux-2.2.26.tar.gz>).
- HSMODEM docs: <https://github.com/ggnkua/Atari_ST_Sources>, path
  `ASM/Various/Harun Scheutzow/HSMO_SRC/CURR/DOKU/ENGLISH/MFP_X.TXT`.

## 2026-12-27: The measurement moved

The tty driver closed on its Hatari results. The Mega STE runs whose overrun counts decide this
thought's urgency are now `backlog/20261227_mfp_serial_megaste_run.md`.
