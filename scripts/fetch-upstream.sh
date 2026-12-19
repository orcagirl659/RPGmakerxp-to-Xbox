#!/usr/bin/env bash
# Fetch mkxp-z at the pinned commit (PR #255: libretro core) into upstream/mkxp-z.
set -euo pipefail
MKXPZ_REPO="https://github.com/mkxp-z/mkxp-z.git"
MKXPZ_REF="refs/pull/255/head"
MKXPZ_COMMIT="720334e9a44bfc3da309f39ef8a07f97b2de7217"   # 2026-12-18

root="$(cd "$(dirname "$0")/.." && pwd)"
dest="$root/upstream/mkxp-z"
if [ ! -d "$dest/.git" ]; then
    git clone --no-checkout "$MKXPZ_REPO" "$dest"
fi
git -C "$dest" fetch --depth 50 origin "$MKXPZ_REF"
git -C "$dest" checkout -q --detach "$MKXPZ_COMMIT"
echo "mkxp-z at $(git -C "$dest" log -1 --format='%h %ad %s' --date=short)"
