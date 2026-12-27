#!/bin/sh
# Start Hatari on disk.img with its modem port on the bridge's link.
# HATARI=/path/to/Hatari.app/Contents/MacOS/... if it isn't found by itself.
cd "$(dirname "$0")" || exit 1
link=${LINK:-/tmp/stlx-serial}
[ -e "$link" ] || { echo "no $link: start tools/slip-host.py first, in another window" >&2; exit 1; }
if [ -z "$HATARI" ]; then
  for h in "$(command -v hatari)" /Applications/Hatari.app/Contents/MacOS/[Hh]atari "$HOME"/Applications/Hatari.app/Contents/MacOS/[Hh]atari; do
    [ -n "$h" ] && [ -x "$h" ] && { HATARI=$h; break; }
  done
fi
[ -n "$HATARI" ] || { echo "Hatari not found; run: HATARI=/path/to/the/binary $0" >&2; exit 1; }
exec "$HATARI" --machine megaste --cpuclock 16 --memsize 4 --monitor mono --tos etos256uk.img \
  --acsi 0=disk.img --rs232-in "$link" --rs232-out "$link" "$@"
