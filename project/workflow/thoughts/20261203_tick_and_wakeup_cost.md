---
type: code
band: v1.0
summary: |
  The timer tick costs 4-6 ms at 16 MHz (a fifth to a third of the CPU, half of it at 8 MHz) and
  a scheduler wakeup 60k cycles; both measured in the fbcon item. Profile them with Hatari and
  trim: HZ, timekeeping and PELT arithmetic, wakeup path. Decides how usable 8 MHz is.
---

# The tick and a wakeup are the 68000's budget: measure and trim them

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Seeded from the fbcon item

`active/20261203_fbcon_st_console.md` measured, with a ring buffer of MFP Timer C counts (81 µs
each) and Hatari's trace:

- `legacy_timer_tick()` takes 53-77 counts, 4.3-6.2 ms, at 16 MHz with interrupts off: 20-30 % of
  the CPU at HZ=50, 40-60 % at 8 MHz. The first boot item measured 165k cycles before its 64-bit
  helper fixes (`project/lessons.md` § "On a 68000 the timer tick is the budget") and never
  re-profiled; this is the number after them, 70-100k cycles.
- Waking an idle kworker costs about 60k cycles (4 ms at 16 MHz): delivering one key to the VT does
  it twice. Context switches keep interrupts off for 1-3 ms.
- Consequences already paid: the keyboard driver had to split into a FIFO and a tasklet, and a
  7812-baud device with a one-byte buffer cannot be served loss-free when two bytes come 1.3 ms
  apart. The time to init is 7 s at 16 MHz and 12 s at 8 MHz.

What to do, in order: profile one tick and one wakeup with Hatari (`profile on` and `profile cycles`
from breakpoint scripts, see `project/lessons.md` § "Hatari's control socket"); then the levers:
HZ=25 by ticking on every other Timer C interrupt (`thoughts/20261203_hz25_alternate_timer_c_ticks.md`,
halves the tick's share, not its length), the timekeeping arithmetic (`timekeeping_advance`, the
clocksource mult/shift), PELT and the fair scheduler's 64-bit math in `scheduler_tick` and
`enqueue_task_fair`, `irq_work_tick`, RCU's tick work; and whatever a wakeup spends 60k cycles on.
The 8 MHz / 4 MB question in `backlog/20261203_atari_st_nommu_linux.md` hinges on this: RAM is
not the limit, the tick is.
