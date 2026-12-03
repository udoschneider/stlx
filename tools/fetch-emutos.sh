#!/bin/bash
# Fetch the EmuTOS 1.4 256k ROM set into build/emutos/ (gitignored). The ROM is
# not committed: Hatari's Debian package ships no TOS image, and EmuTOS is GPL
# but a binary we would rather pin by URL and checksum than carry in git.
#
# Usage: tools/fetch-emutos.sh            -> build/emutos/etos256uk.img
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
dest=${EMUTOS_DIR:-$here/build/emutos}
ver=1.4
zip="emutos-256k-$ver.zip"
url="https://sourceforge.net/projects/emutos/files/emutos/$ver/$zip/download"
mkdir -p "$dest"
if [ ! -f "$dest/etos256uk.img" ]; then
  echo "fetching $zip"
  curl -fsSL -o "$dest/$zip" "$url"
  unzip -q -o -j "$dest/$zip" "emutos-256k-$ver/etos256uk.img" "emutos-256k-$ver/readme.txt" -d "$dest"
  rm -f "$dest/$zip"
fi
ls -l "$dest/etos256uk.img"
