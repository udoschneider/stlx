# UNARJ-ST on disk 1 of the floppy set: provenance and terms

`tools/dist.sh` puts an ST unarchiver on the first floppy of the distribution
set so that a machine whose only transport is the floppy drive needs nothing
else. The binary is not committed; the script fetches the package below,
checks its sha256 against the one pinned in the script, and takes two files
out of it. This file records which binary that is, why, and under what terms
it is shipped. (The distribution item in `project/workflow/` has the spike
log.)

## What is shipped

| On disk 1   | From the package | Size   | sha256 |
| ----------- | ---------------- | ------ | ------ |
| `UNARJ.TTP` | `unarj.ttp`      | 71,064 | `ebec4a54ac580c7ea128551b01c8e9fa444516c908871ce7727f088338465d4b` |
| `UNARJ.TXT` | `unarj.txt`      | 27,325 | `5689a5e02477fc464ec4f8083d685dd949c61a8c67f8f565c474ccc5455afd01` |

Package: `arj_992a.lzh`, "UNARJ-ST 9.92 (rev. I_A/Ni! 2.024: created @ Oct 5
1994)" by Insh_Allah and Mr Ni! of the TOS-crew, distributed through the M()ir
Brandts Honk BBS; "compatible with: ARJ 2.41". sha256 of the package:
`157da6deb2161a47107caaaf2e1039eeba94080535f15e5f6be089bf2ed2fc45`.

URL (the Atari Compendium CD, Toad Computers 1994, as served by discmaster):
<https://discmaster.textfiles.com/file/5622/The%20Atari%20Compendium%20(Toad%20Computers)%20(1994).iso/files/compress/arj_992a.lzh>

The package also holds `unarj_jr.ttp` (a 40 KB "Junior" build with fewer
options, multi-volume included), `unarj_pr.ttp`, `unarjjrg.ttp` (German), the
TOS-crew's `arjbeta.ttp` packer, and the texts `history.txt`, `changes.log`,
`tos-crew.txt`, `2_b_done.txt`.

## Why this one

The better-known ST port, UNARJ 2.30 by Gero Zahn (1991, on the Atari Journal
PD disk 296, <https://atariuptodate.de/en/1906/unarj>), has **no multi-volume
code at all**: its `UNARJ.C` reads the volume flags only to print them in a
listing, and its usage text offers `e`, `x`, `t`, `l`, `v`. A file split across
two floppies cannot come out of it.

UNARJ-ST 9.92 extracts split archives and pauses for the disk exchange:

```
x -~k -y A:\STLX.ARJ
```

`x` extracts, `-~k` waits for a key before the first archive and before every
further volume (so the disk can be swapped), `-y` answers the other questions
with yes. It extracts into a folder named after the archive (`STLX`) next to
its own current directory. Verified in Hatari with EmuTOS 1.4 (Mega STE, 16 MHz,
4 MB): a two-volume set over a floppy swap, all files byte-identical with the
build (`tools/floppy-test.sh`).

## Terms

The authors' text (`history.txt` in the package, "Some crap about copyright,
warez and all that sort of shit"), quoted:

> This package (ARJ*.*) is mind-warez (You should at least feel guilty when
> you don't send us a message or a postcard). Everything you do or don't is
> your own problem: blowing fuzes and melting Atari computers are not included
> in the insurance policy. Anything else is neither.

and, on copying the program without its manual:

> In exchange for this extra 20K code you have the complete manual inside the
> .TTP (Still there are a lot of [people] that dare to copy the executables
> without adding the proper documentation which was supplied with the
> original: this way you can derive the documentation every time again and
> again!)

So: free to copy, no warranty, ship it with its documentation. Disk 1 carries
`UNARJ.TXT` (the manual, 27 KB) next to `UNARJ.TTP`; the manual is also inside
the binary (`UNARJ.TTP -?`). The original UNARJ licence by Robert K. Jung
(`unarj.txt` of UNARJ 2.41, reproduced in the 2.30 port's source) allows free
distribution of UNARJ "in its original unmodified state" and for no charge;
the TOS-crew program is a rewrite ("shares no code with the original
UNARJ230"), so its own terms above are the ones that apply.

## Reopen when

- The ST unarchiver on disk 1 should change (a verified multi-volume
  unzipper would let the floppy set be ZIP like the single archive).
- discmaster stops serving the package: the Atari Compendium ISO is also on
  archive.org; re-pin the URL, keep the hashes.
