---
type: code
priority: Nice to Have
band: later
depends_on: [gcc68k_megaste_run]
---

# GCC with joolzg's patches as the default compiler, the stock one as the option

| Stage   | Date       |
| ------- | ---------- |
| Thought | 2027-01-01 |
| Backlog | 2027-01-01 |

## 2027-01-01: Initial thought

The maintainer asked whether to swap the two: the patched compiler by default, today's with `STLX_CC=stock`. The answer
was yes, with the next release, once two conditions hold:

1. **The Mega STE run passes:** `backlog/20270101_gcc68k_megaste_run.md`.
2. **The licence is clear and the patches are in our repository.** gcc-68k had no licence file on 2027-01-01; the
   report to joolzg asks for one.

**For it** (measured in `completed/20270101_gcc_68k_compiler.md`): 60 KB more available with `LINUX.TTP`, 96 KB with
`NETLINUX.TTP`, most things 8 to 11% faster, real GCC bugs fixed, and the suite's results equal to stock's in Hatari.

**Against it:**

- The repository is days old and changes several times a day. A bug in a new optimization can show late, and only in
  some code. Answer: the commit is pinned, and a build with both compilers tells whether the compiler is at fault.
- We depend on one person's repository: if it goes, nobody can build the toolchain from scratch. Answer: condition 2.
- Everybody who builds stlx needs the new toolchain, a build of about 25 minutes.

**How this got here:** the arguments above come from the conversation in which the maintainer accepted the item and its two
conditions. There were no separate Socratic and adversarial rounds, and the criteria below are a proposal. Spar both
before activation.

## Acceptance criteria

- Without `STLX_CC`, every build and test script uses the patched compiler; `STLX_CC=stock` gives today's. The output
  directories stay apart, and no old output of the other compiler is mistaken for the new default's
- The patches are in the repository with their licence and credit to joolzg, and `tools/toolchain-build.sh` builds
  from them without fetching gcc-68k
- The full suite passes with both compilers
- `README.md`, `docker/README.md` and `project/reference/build-and-test.md` describe the new default, and the
  release notes name the change

## Out of scope

- Removing the stock compiler
- A newer version of the patches than the one tested, unless the licence or a bug requires it
- rg-cc: 0.14.2 can't compile the kernel (tried 2027-01-01: no `__typeof_unqual__`, `__auto_type` or `__label__`, and
  the jump target of `asm goto` is dropped)
