---
type: code
band: later
gates: [when-evidence]
depends_on: [first_boot_hatari_natfeats]
summary: |
  If the 8 MHz STFM needs HZ=25 like nugget and Mackerel-08, tick on every other MFP Timer C
  interrupt (the 8-bit counter cannot go below 48 Hz) and keep the 12288 Hz clocksource continuous.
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
