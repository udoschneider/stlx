#!/bin/bash
# One archive to carry to a Mac: the installed disk image, EmuTOS, the
# networking bridge, a start script for Hatari and the documentation.
#
# Usage: tools/mac-package.sh [-r RELEASE] [-o DIR]
#   -r RELEASE  the release directory (default build/release, tools/build-all.sh)
#   -o DIR      where the archive goes (default build/dist)
#
# Writes DIR/stlx-mac-<version>.tar.gz, <version> = git describe --always
# --dirty --tags. The guide and the start script come from tools/mac/. The
# version names the checkout; BUILD.txt in the archive also has the checksums
# of the release's kernels and disk image, which may be older. Hatari and
# libslirp are not in it (brew install libslirp).
# How to use the archive: project/reference/networking.md.
#
# Exit status: 0 written; 1 something is missing or could not be packed;
# 2 usage.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/tools/cc.sh"   # $bld and $xtools: which compiler
rel=$bld/release
out=$bld/dist
while getopts "r:o:h" opt; do
  case $opt in
    r) rel=$OPTARG ;; o) out=$OPTARG ;;
    h) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
    *) exit 2 ;;
  esac
done
emutos=$here/build/emutos
for f in "$rel/disk.img" "$rel/VMLINUX.BIN" "$rel/NETLINUX.BIN" "$rel/README.TXT" "$emutos/etos256uk.img" "$emutos/readme.txt"; do
  [ -f "$f" ] || { echo "mac-package: no $f (tools/build-all.sh, tools/fetch-emutos.sh)" >&2; exit 1; }
done
version=$(cd "$here" && git describe --always --dirty --tags 2>/dev/null) || version=unknown
[ "${STLX_CC:-stock}" = stock ] || version=$version-$STLX_CC
name=stlx-mac-$version
stage=$(mktemp -d) || exit 1
trap 'rm -rf "$stage"' EXIT
p=$stage/$name
set -e
mkdir -p "$p/tools" "$p/docs/reference" "$out"
cp "$rel/disk.img" "$emutos/etos256uk.img" "$p/"
cp "$here/tools/slip-host.py" "$here/tools/slip-vj-test.py" "$here/tools/serial-term.py" "$here/tools/serial-xfer.py" "$p/tools/"
install -m 755 "$here/tools/mac/start-hatari.sh" "$p/start-hatari.sh"
sed "s/@VERSION@/$version/" "$here/tools/mac/START-HERE.md.in" > "$p/START-HERE.md"
# the README moves into docs/, so its pictures are one level closer
sed 's#(docs/screenshots/#(screenshots/#g' "$here/README.md" > "$p/docs/README.md"
cp -r "$here/docs/screenshots" "$p/docs/"
cp "$rel/README.TXT" "$p/docs/README-ST.TXT"
cp "$emutos/readme.txt" "$p/docs/EMUTOS-README.txt"
cp "$here"/docs/*.md "$p/docs/"
cp "$here"/project/reference/*.md "$p/docs/reference/"
{
  echo "stlx $version"
  (cd "$rel" && sha256sum VMLINUX.BIN NETLINUX.BIN disk.img)
} > "$p/BUILD.txt"
tar -C "$stage" --owner=0 --group=0 --numeric-owner -czf "$out/$name.tar.gz" "$name"
echo "== $out/$name.tar.gz"
tar -tzf "$out/$name.tar.gz"
