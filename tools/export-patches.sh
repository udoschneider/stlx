#!/bin/bash
# Regenerate kernel/patches/ from the commits on top of BASE in build/linux.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
src=${LINUX_DIR:-$here/build/linux}
read -r _repo sha < "$here/BASE"
rm -f "$here"/kernel/patches/*.patch
mkdir -p "$here/kernel/patches"
git -C "$src" format-patch -q --no-signature --zero-commit --no-numbered -o "$here/kernel/patches" "$sha"..HEAD >/dev/null
ls "$here/kernel/patches"
