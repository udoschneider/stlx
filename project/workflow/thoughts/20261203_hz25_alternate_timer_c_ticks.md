---
type: code
band: later
gates: [when-evidence]
depends_on: [first_boot_hatari_natfeats]
summary: |
  Done in patch 0020: HZ=25 with a tick on every other MFP Timer C interrupt and the 12288 Hz
  clocksource unchanged. Kept until the Mega STE run; see tick_and_wakeup_cost for the numbers.
---

# HZ=25 by ticking on every other Timer C interrupt

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2026-12-03 |

## 2026-12-03: Seed from the first boot close-out

The ST platform runs HZ=50 because MFP Timer C at 2.4576 MHz / 200 / 246 = 49.95 Hz is the
slowest rate its 8-bit counter reaches directly, and HZ=100 saturated a 16 MHz 68000 (tick about
165k cycles before the fast 64-bit helpers; see `completed/20261203_first_boot_hatari_natfeats.md`).
nugget-linux (7.8 MHz Mac Plus) and Mackerel-08 chose HZ=25. If the 8 MHz stock ST configuration
(initiative acceptance criterion) turns out to spend too much of its CPU in the tick, call
`legacy_timer_tick(1)` on every other Timer C interrupt and leave the clocksource at 12288 Hz with
246 counts per interrupt, so time stays continuous while the scheduler runs at 25 Hz. Evidence
first: profile the 8 MHz boot the way the first boot item did.

## 2026-12-27: Done as sketched (patch 0020)

The evidence came from `thoughts/20261203_tick_and_wakeup_cost.md`: after the other cuts a tick
still took about a third of an 8 MHz CPU at 50 Hz. HZ=25 brought a computing loop from 6.5 s to
5.8 s there, and from 2.7 s to 2.5 s at 16 MHz.
