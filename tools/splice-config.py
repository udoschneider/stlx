#!/usr/bin/env python3
"""Splice a kconfig fragment into a .config: every symbol the fragment sets
replaces that symbol's line in the .config, the rest is appended; the last
line for a symbol in the fragment wins. The lines applied are written to
fragment.effective for a check against the configured result.

Usage: splice-config.py .config fragment

Used by tools/busybox-build.sh, because BusyBox's kconfig resets a
KCONFIG_ALLCONFIG fragment in its second allnoconfig pass; "make oldconfig"
afterwards settles the dependencies. Run with python3 -I.
"""
import re
import sys

SYM = re.compile(r"^(?:(CONFIG_\w+)=|# (CONFIG_\w+) is not set)")


def symbol(line):
    m = SYM.match(line)
    return (m.group(1) or m.group(2)) if m else None


def main(config, fragment):
    # the last line for a symbol wins, so an extra fragment can override
    last = {}
    for l in open(fragment):
        if symbol(l):
            last[symbol(l)] = l.rstrip("\n")
    frag = list(last.values())
    taken = set(last)
    kept = [l.rstrip("\n") for l in open(config) if symbol(l) not in taken]
    with open(config, "w") as f:
        f.write("\n".join(kept + frag) + "\n")
    # what the caller may check against the configured result
    with open(fragment + ".effective", "w") as f:
        f.write("\n".join(frag) + "\n")
    print("%d fragment lines spliced" % len(frag))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
