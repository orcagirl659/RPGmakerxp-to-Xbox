#!/usr/bin/env bash
# Fetch mkxp-z at the pinned commit (PR #255: libretro core) into upstream/mkxp-z.
set -euo pipefail
MKXPZ_REPO="https://github.com/mkxp-z/mkxp-z.git"
MKXPZ_REF="refs/pull/255/head"
MKXPZ_COMMIT="f68346c855b08b10cd78c9dd4c1e369645821be7"   # 2026-12-21

root="$(cd "$(dirname "$0")/.." && pwd)"
dest="$root/upstream/mkxp-z"
if [ ! -d "$dest/.git" ]; then
    git clone --no-checkout "$MKXPZ_REPO" "$dest"
fi
git -C "$dest" fetch --depth 50 origin "$MKXPZ_REF"
git -C "$dest" checkout -q --detach "$MKXPZ_COMMIT"
echo "mkxp-z at $(git -C "$dest" log -1 --format='%h %ad %s' --date=short)"
