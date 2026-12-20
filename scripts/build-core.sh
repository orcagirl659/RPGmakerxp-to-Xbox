#!/usr/bin/env bash
# Stage 2: build the mkxp-z libretro core for Windows from the stage 1 sandbox.
#   ./scripts/build-core.sh uwp     UWP x64 core for RetroArch UWP on Xbox  (default)
#   ./scripts/build-core.sh win64   desktop win64 core, the baseline for desktop RetroArch
#   ./scripts/build-core.sh linux   native Linux core, only for the headless test runner (scripts/test-game.sh)
# Output: out/core-<target>/mkxp-z_libretro.dll
set -euo pipefail
target="${1:-uwp}"
case "$target" in
    uwp|win64|linux) ;;
    *) echo "usage: $0 [uwp|win64|linux]" >&2; exit 2 ;;
esac
root="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$root/build/sandbox-out/sandbox.wasm" ] || { echo "No stage 1 sandbox in build/sandbox-out: run scripts/build-sandbox.sh first." >&2; exit 1; }

podman build -t rmxp-xbox-core -f "$root/docker/core.Containerfile" "$root/docker"
mkdir -p "$root/build" "$root/ccache" "$root/out"
podman run --rm -v "$root:/work:z" -e CCACHE_DIR=/work/ccache rmxp-xbox-core \
    bash /work/scripts/container/build-core.sh "$target"
echo "Core: $(ls "$root"/out/core-"$target"/*.dll "$root"/out/core-"$target"/*.so 2>/dev/null)"
