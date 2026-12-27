---
type: code
band: v1.0
summary: |
  Done in patches 0018-0020: programs no longer take the HBL, the tick costs 51k cycles instead of
  100k and runs at 25 Hz; computing on an 8 MHz ST is 2.5 times as fast, a pipe round trip too, in
  Hatari. Open: a run on the Mega STE; timekeeping and IRQ overhead are what is left of a tick.
---

# The tick and a wakeup are the 68000's budget: measure and trim them

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Seeded from the fbcon item

`completed/20261203_fbcon_st_console.md` measured, with a ring buffer of MFP Timer C counts (81 µs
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

## 2026-12-03: Why the Mac Plus copes: nugget's two levers

Checked in `build/nugget-linux/patches/linux-7.3.5-macplus.patch` at the maintainer's question. (1)
nugget runs **HZ=25**, with the Kconfig comment "each tick costs ~40k 68000 cycles (timekeeping,
PELT), so fewer ticks leave more of the 7.8 MHz CPU for real work"; our HZ=50 doubles the share.
(2) nugget registers **no clocksource**: `sched_clock` is jiffies-based and `update_wall_time`
runs on the jiffies clocksource, while we register MFP Timer C at 12288 Hz, which costs a 64-bit
mult-and-shift and an interrupts-off register read per tick; our tick measured 69-100k cycles
against their 40k, and that is the likeliest reason, to be confirmed by the first profile. Order
of work: profile one tick; HZ=25 by `legacy_timer_tick` on every other Timer C interrupt
(`thoughts/20261203_hz25_alternate_timer_c_ticks.md`, ten lines, the clocksource keeps counting
every interrupt, account for lost ticks as nugget does); then try the jiffies clocksource and see
what the 12288 Hz resolution was buying.

## 2026-12-27: Profiled and trimmed (patches 0018 to 0020)

Measured in Hatari with a test program (not in the repository): a register-only loop of 36M cycles,
and 200 one-byte round trips between two processes through two pipes. The profile of the loop
showed three things.

- **The HBL reached programs.** `start_thread()` left them at IPL 0, so the parked `rte` ran on
  every scan line, 102,125 times in 4 s. Patch 0018 starts them at IPL 2. Not suspected here before.
- **A tick cost 100k cycles.** Patch 0019 takes nugget's cuts: no fair server, no load averages, no
  fast timekeeper copies, cheap vruntime products and `sched_clock()`. 51k cycles after it.
- **At 8 MHz that is still a third of the CPU at 50 Hz.** Patch 0020: HZ=25 on every other Timer C
  interrupt (`thoughts/20261203_hz25_alternate_timer_c_ticks.md`).

| Machine, test | Before | 0018 | + 0019 | + 0020 |
| --- | --- | --- | --- | --- |
| ST 8 MHz, loop | 14.2 s | 9.1 s | 6.5 s | 5.8 s |
| ST 8 MHz, round trips | 8.4 s | 7.7 s | 3.8 s | 3.3 s |
| Mega STE 16 MHz, loop | 4.1 s | 3.2 s | 2.7 s | 2.5 s |
| Mega STE 16 MHz, round trips | 4.3 s | 4.1 s | 2.3 s | 2.0 s |

Three such loops at once on the 8 MHz ST: 93 s before, 24 s after, each getting the same share.
Boot to init from the ext2 root: 17.7 s to 12.0 s at 8 MHz, 10.0 s to 8.3 s at 16 MHz.
`MemAvailable` with `sl0` up: 788 KB, from 792 KB.

Not taken: nugget's 100 ms base slice (against a livelock not seen here), and the jiffies
clocksource, which would cost the 12288 Hz resolution to save part of `__timekeeping_advance`
(7k cycles a tick). The price of what was taken: sleeps and timeouts round to 40 ms, and a real-time
task that never sleeps locks out the rest. Not run on the Mega STE.
