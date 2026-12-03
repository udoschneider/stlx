#!/bin/bash
# Fetch the kernel tree this project builds on and apply our patches.
#
# The base is the commit named in BASE (crmaykish/mackerel-linux at the
# "Linux 7.3.5 baseline", which is vanilla 7.3.5; the Mackerel boards live on
# that repository's `mackerel` branch and are a reference, not a base). The
# Atari ST platform is the patch series in kernel/patches/, applied with
# `git am` on a branch called `atarist`, so the result is a git tree you can
# work in and regenerate the series from (tools/export-patches.sh).
#
# Usage: tools/fetch-kernel.sh            -> build/linux at BASE + patches
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
dest=${LINUX_DIR:-$here/build/linux}
read -r repo sha < "$here/BASE"
url="https://github.com/$repo"

if [ ! -d "$dest/.git" ]; then
  mkdir -p "$dest"
  git -C "$dest" init -q
  git -C "$dest" remote add origin "$url"
  echo "fetching $repo at $sha (shallow)"
  git -C "$dest" fetch -q --depth 1 origin "$sha"
  git -C "$dest" checkout -q -b atarist FETCH_HEAD
fi

head=$(git -C "$dest" rev-parse HEAD)
if [ "$head" = "$sha" ]; then
  shopt -s nullglob
  patches=("$here"/kernel/patches/*.patch)
  if [ ${#patches[@]} -gt 0 ]; then
    echo "applying ${#patches[@]} patch(es)"
    git -C "$dest" am -q "${patches[@]}"
  fi
else
  echo "build/linux is at $head, not at BASE; leaving it alone"
fi
git -C "$dest" log --oneline "$sha"..HEAD | sed 's/^/  /'
